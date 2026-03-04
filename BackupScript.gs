/**
 * BACKUP SERVICE (Immutable Register + Diff Log + History Sync)
 * - Reads from MAIN_SPREADSHEET_ID (only to snapshot state for diff).
 * - Writes to BACKUP_SPREADSHEET_ID and ACTION_SPREADSHEET_ID.
 * - History Logic: Syncs (Replaces) history for updated users, Preserves history for deleted users.
 */
// --- 🔴 CONFIGURATION 🔴 ---
const MAIN_SPREADSHEET_ID = "1HbY0n8Z2znab64P9nMTyUObf_xiKx3yj_G4rkgSlCDc";
const BACKUP_SPREADSHEET_ID = "1_aGCcz3kBhvkKGOB-tYsYNB2eNcT1Zpk6DAWC_v4MbE";
const ACTION_SPREADSHEET_ID = "1JIWMLur_VPA5mOFzvOop76-4-PXNPUNE5G_gSkMT9ZM";



function doGet(e) { return handleRequest(e); }
function doPost(e) { return handleRequest(e); }
function handleRequest(e) {
    const lock = LockService.getScriptLock();
    lock.tryLock(30000);
    try {
        const action = e.parameter.action;
        // --- LOG FETCH ---
        if (action === 'getLogs') {
            return getLogs();
        }
        if (e.postData) {
            const data = JSON.parse(e.postData.contents);
            if (action === 'create') return processCreate(data);
            if (action === 'update') return processUpdate(data);
            if (action === 'delete') return processDelete(data.id);
            if (action === 'recover') return processRecovery(data);
        }
        return ContentService.createTextOutput(JSON.stringify({ result: "ignored" })).setMimeType(ContentService.MimeType.JSON);
    } catch (err) {
        console.error("BACKUP SCRIPT CRASH: " + (err.stack || err.toString()));
        return ContentService.createTextOutput(JSON.stringify({ error: err.toString() })).setMimeType(ContentService.MimeType.JSON);
    } finally {
        lock.releaseLock();
    }
}
// ==========================================
// 🛠️ PROCESSORS
// ==========================================
function getLogs() {
    const ss = SpreadsheetApp.openById(ACTION_SPREADSHEET_ID);
    const sheet = ss.getSheets()[0];
    const data = sheet.getDataRange().getValues();
    const logs = [];
    for (let i = 1; i < data.length; i++) {
        const row = data[i];
        logs.push({
            actionId: row[0],
            customerId: row[1],
            actionType: row[2],
            timestamp: row[3],
            content: row[4]
        });
    }
    // Sort by timestamp desc (newest first)
    logs.sort((a, b) => new Date(b.timestamp) - new Date(a.timestamp));
    return ContentService.createTextOutput(JSON.stringify(logs)).setMimeType(ContentService.MimeType.JSON);
}
function processCreate(data) {
    logActionToTable("INSERT", data.id);
    // Rule 1: Save to Backup Table on Create
    appendToBackupRegister(data);
    return jsonResponse({ result: "success", type: "INSERT" });
}
function processUpdate(data) {
    // Rule 2: Log Changes only. DO NOT update Backup Table.
    // 1. Log Action
    if (data.diff) {
        // Client sent diff (Preferred)
        logActionToTable("EDIT", data.id, data.diff);
    } else {
        // Fallback: This is risky if Live Table is already updated.
        const oldData = getCustomerSnapshot(data.id);
        const diff = calculateDiff(oldData, data);
        if (Object.keys(diff).length > 0) {
            logActionToTable("EDIT", data.id, diff);
        } else {
            logActionToTable("EDIT_NO_CHANGE", data.id, { note: "Server calculation found no diff (Client sent none)" });
        }
    }
    // 2. Sync History 
    // (Assuming we still want granular history in Backup even if Register is locked)
    if (data.history) {
        syncBackupHistory(data.id, data.history);
    }
    // 3. Update Register (Upsert) - ❌ DISABLED PER USER RULE
    // updateBackupRegister(data); 
    return jsonResponse({ result: "success", type: "EDIT" });
}
function processDelete(id) {
    logActionToTable("DELETE", id);
    // Rule 3: Do NOT delete from Backup Table.
    return jsonResponse({ result: "success", type: "DELETE" });
}
// ==========================================
// 🛡️ RECOVERY SYSTEM (Trusted Mode)
// ==========================================
function processRecovery(data) {
    const customerId = String(data.id).trim();
    if (!customerId) return jsonResponse({ result: "error", error: "Missing Customer ID" });
    if (customerExistsInLive(customerId)) {
        return jsonResponse({ result: "error", error: "Customer already active in Live table. Delete first." });
    }
    // 🔴 THIS WAS THE MISSING FUNCTION CAUSER
    let customer = getBackupSnapshot(customerId);
    if (!customer) {
        return jsonResponse({ result: "error", error: "Customer not found in Backup Register" });
    }
    const logs = getActionLogsForCustomer(customerId);
    logs.sort((a, b) => new Date(a.timestamp) - new Date(b.timestamp));
    logs.forEach(log => {
        if (log.type === 'EDIT' && log.content) {
            try {
                const changes = JSON.parse(log.content);
                Object.keys(changes).forEach(field => {
                    if (changes[field] && changes[field].to !== undefined) {
                        customer[field] = changes[field].to;
                        if (customer.extraDetails && customer.extraDetails[field] !== undefined) {
                            customer.extraDetails[field] = changes[field].to;
                        }
                    }
                });
            } catch (e) {
                Logger.log("Skipping corrupt log: " + e.toString());
            }
        }
    });
    restoreCustomerToLive(customer);
    logActionToTable("RECOVER", customerId, { method: "Secure Recovery" });
    const history = getBackupHistory(customerId);
    if (history.length > 0) {
        restoreHistoryToLive(customerId, history);
    }
    return jsonResponse({ result: "success", message: "Recovery Complete" });
}
// ==========================================
// 📋 WRITERS
// ==========================================
function logActionToTable(type, customerId, contentObj) {
    try {
        const ss = SpreadsheetApp.openById(ACTION_SPREADSHEET_ID);
        const sheet = ss.getSheets()[0];
        const actionId = Utilities.getUuid();
        const timestamp = new Date().toISOString();
        const cid = String(customerId || "unknown");
        const content = contentObj ? JSON.stringify(contentObj) : "";
        sheet.appendRow([actionId, cid, type, timestamp, content]);
    } catch (e) {
        Logger.log("Action Log Failed: " + e.toString());
    }
}
function appendToBackupRegister(data) {
    try {
        const ss = SpreadsheetApp.openById(BACKUP_SPREADSHEET_ID);
        const sheet = ss.getSheets()[0];
        let phonesStr = "";
        if (Array.isArray(data.phones)) phonesStr = data.phones.join(", ");
        else if (data.phones) phonesStr = String(data.phones);
        const extraDetails = JSON.stringify(data.extraDetails || {});
        const timestamp = new Date().toISOString();
        const rowValues = [
            String(data.id),
            data.name || "",
            phonesStr,
            data.location || "",
            data.postNo || "",
            data.address || "",
            data.macAddress || "",
            data.signal || "",
            data.balance || "0",
            data.status || "",
            extraDetails,
            timestamp
        ];
        sheet.appendRow(rowValues);
        if (data.history && data.history.length > 0) {
            syncBackupHistory(data.id, data.history);
        }
    } catch (e) {
        Logger.log("Backup Register Failed: " + e.toString());
    }
}

function syncBackupHistory(customerId, historyArray) {
    try {
        const ss = SpreadsheetApp.openById(BACKUP_SPREADSHEET_ID);
        let sheet = ss.getSheetByName("History");
        if (!sheet) {
            sheet = ss.insertSheet("History");
        }

        const cid = String(customerId);
        const data = sheet.getDataRange().getValues();
        const newData = [];

        // GUARANTEE EXACTLY 6 COLUMNS
        const padRow = (row) => [
            row[0] != null ? row[0] : "",
            row[1] != null ? row[1] : "",
            row[2] != null ? row[2] : "",
            row[3] != null ? row[3] : "",
            row[4] != null ? row[4] : "",
            row[5] != null ? row[5] : ""
        ];

        if (data.length > 0 && String(data[0][0]).trim() !== "") {
            newData.push(padRow(data[0]));
        } else {
            newData.push(["customer_id", "date", "particulars", "amount", "type", "paid_on"]);
        }

        for (let i = 1; i < data.length; i++) {
            if (data[i].length > 0 && String(data[i][0]) !== cid && String(data[i][0]).trim() !== "") {
                newData.push(padRow(data[i]));
            }
        }

        if (historyArray && Array.isArray(historyArray)) {
            historyArray.forEach(h => {
                newData.push([
                    cid,
                    h.date || "",
                    h.particulars || "",
                    h.amount || "0",
                    h.status || "",
                    h.paid_on || ""
                ]);
            });
        }

        if (newData.length > 0) {
            sheet.clearContents();
            // HARDCODE 6 columns width, removing any chance of setValues failure
            sheet.getRange(1, 1, newData.length, 6).setValues(newData);
        }
    } catch (e) {
        Logger.log("Backup History Sync Failed: " + e.toString());
    }
}



// ==========================================
// 🔍 READERS
// ==========================================
// --- HELPER: Get Snapshot from Backup for Recovery ---
function getBackupSnapshot(id) {
    const ss = SpreadsheetApp.openById(BACKUP_SPREADSHEET_ID);
    const sheet = ss.getSheets()[0];
    const data = sheet.getDataRange().getValues();
    for (let i = 1; i < data.length; i++) {
        if (String(data[i][0]) === String(id)) {
            const row = data[i];
            // Matches Column Order in appendToBackupRegister
            return {
                id: row[0],
                name: row[1],
                phones: row[2], // Will need splitting if string
                location: row[3],
                postNo: row[4],
                address: row[5],
                macAddress: row[6],
                signal: row[7],
                balance: row[8],
                status: row[9],
                extraDetails: row[10] ? JSON.parse(row[10] || '{}') : {}
            };
        }
    }
    return null;
}
function getCustomerSnapshot(id) {
    const ss = SpreadsheetApp.openById(MAIN_SPREADSHEET_ID);
    const custSheet = ss.getSheetByName("Customers");
    const custData = custSheet.getDataRange().getValues();
    let customerObj = null;
    for (let i = 1; i < custData.length; i++) {
        if (String(custData[i][0]) === String(id)) {
            const row = custData[i];
            customerObj = {
                id: row[0], name: row[1], phones: row[2], location: row[3],
                postNo: row[4], address: row[5], macAddress: row[6], signal: row[7],
                balance: row[8], status: row[9],
                extraDetails: row[10] ? JSON.parse(row[10] || '{}') : {},
                updated_at: row[11]
            };
            if (customerObj.extraDetails.rent) customerObj.rent = customerObj.extraDetails.rent;
            if (customerObj.extraDetails.rechargeDay) customerObj.rechargeDay = customerObj.extraDetails.rechargeDay;
            break;
        }
    }
    return customerObj;
}
function calculateDiff(oldData, newData) {
    if (!oldData) return { note: "Old data not found" };
    const changes = {};
    const norm = (val) => String(val || "").trim();
    const fields = ['name', 'location', 'postNo', 'address', 'macAddress', 'signal', 'balance', 'status', 'rent', 'rechargeDay'];
    fields.forEach(f => {
        const v1 = norm(oldData[f]);
        const v2 = norm(newData[f]);
        if (v1 !== v2) changes[f] = { from: v1, to: v2 };
    });
    const normPhones = (val) => {
        if (!val) return "";
        let arr = [];
        if (Array.isArray(val)) arr = val;
        else arr = String(val).split(',');
        return arr.map(s => String(s).trim()).filter(s => s !== "").join(", ");
    };
    const p1 = normPhones(oldData.phones);
    const p2 = normPhones(newData.phones);
    if (p1 !== p2) changes['phones'] = { from: p1, to: p2 };
    return changes;
}
function getActionLogsForCustomer(id) {
    const ss = SpreadsheetApp.openById(ACTION_SPREADSHEET_ID);
    const sheet = ss.getSheets()[0];
    const data = sheet.getDataRange().getValues();
    const logs = [];
    for (let i = 1; i < data.length; i++) {
        if (String(data[i][1]) === id) {
            logs.push({
                type: data[i][2],
                timestamp: data[i][3],
                content: data[i][4]
            });
        }
    }
    return logs;
}
function getBackupHistory(id) {
    const ss = SpreadsheetApp.openById(BACKUP_SPREADSHEET_ID);
    const sheet = ss.getSheetByName("History");
    if (!sheet) return [];
    const data = sheet.getDataRange().getValues();
    const history = [];
    for (let i = 1; i < data.length; i++) {
        if (String(data[i][0]) === id) {
            history.push({
                date: data[i][1],
                particulars: data[i][2],
                amount: data[i][3],
                status: data[i][4],
                paid_on: data[i][5]
            });
        }
    }
    return history;
}
function customerExistsInLive(id) {
    const ss = SpreadsheetApp.openById(MAIN_SPREADSHEET_ID);
    const sheet = ss.getSheetByName("Customers");
    const data = sheet.getDataRange().getValues();
    for (let i = 1; i < data.length; i++) {
        if (String(data[i][0]) === id) return true;
    }
    return false;
}
function restoreCustomerToLive(c) {
    const ss = SpreadsheetApp.openById(MAIN_SPREADSHEET_ID);
    const sheet = ss.getSheetByName("Customers");
    const extraJson = JSON.stringify(c.extraDetails || {});
    const row = [
        c.id, c.name, c.phones, c.location, c.postNo, c.address, c.macAddress, c.signal, c.balance, c.status, extraJson, new Date().toISOString()
    ];
    sheet.appendRow(row);
}
function restoreHistoryToLive(customerId, historyList) {
    const ss = SpreadsheetApp.openById(MAIN_SPREADSHEET_ID);
    let sheet = ss.getSheetByName("History");
    if (!sheet) sheet = ss.insertSheet("History");
    historyList.forEach(h => {
        sheet.appendRow([customerId, h.date, h.particulars, h.amount, h.status, h.paid_on]);
    });
}
function jsonResponse(obj) {
    return ContentService.createTextOutput(JSON.stringify(obj)).setMimeType(ContentService.MimeType.JSON);
}