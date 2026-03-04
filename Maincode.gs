/**
 * Google Apps Script for Datatable Backend
 * UPDATED for New Column Structure
 */
// REPLACED WITH YOUR ACTUAL GOOGLE SHEET ID
const SPREADSHEET_ID = "1HbY0n8Z2znab64P9nMTyUObf_xiKx3yj_G4rkgSlCDc";
const BACKUP_ID = "1_aGCcz3kBhvkKGOB-tYsYNB2eNcT1Zpk6DAWC_v4MbE";



function doGet(e) {
    return handleRequest(e);
}
function doPost(e) {
    return handleRequest(e);
}
function handleRequest(e) {
    const lock = LockService.getScriptLock();
    lock.tryLock(10000);
    try {
        const action = e.parameter.action;
        if (action === 'getCustomers') {
            return getCustomers();
        } else if (action === 'getEmployees') {
            return getEmployees();
        } else if (e.postData) {
            const data = JSON.parse(e.postData.contents);
            if (action === 'create' || action === 'update') {
                return saveCustomer(data, action === 'create');
            } else if (action === 'delete') {
                return deleteCustomer(data.id);
            } else if (action === 'saveEmployee') {
                return saveEmployee(data);
            } else if (action === 'deleteEmployee') {
                return deleteEmployee(data.id);
            }
        }
        return ContentService.createTextOutput(JSON.stringify({ error: "Invalid Action" })).setMimeType(ContentService.MimeType.JSON);
    } catch (err) {
        console.error("MAIN SCRIPT CRASH: " + (err.stack || err.toString()));
        return ContentService.createTextOutput(JSON.stringify({ error: err.toString() })).setMimeType(ContentService.MimeType.JSON);
    } finally {
        lock.releaseLock();
    }
}
// --- ROBUST ID GENERATION ---
function getNextId() {
    
    try {
        var ss = SpreadsheetApp.openById(BACKUP_ID);
        var sheet = ss.getSheets()[0];
        var lastRow = sheet.getLastRow();
        if (lastRow <= 1) return 1001;
        // SAFE ID GENERATION: Scan ALL IDs to find the highest number
        // This ignores blank rows or bad "NaN" data
        var ids = sheet.getRange(2, 1, lastRow - 1, 1).getValues().flat();
        var maxId = 1000;
        ids.forEach(id => {
            var num = parseInt(id);
            // Only count if it's a valid number
            if (!isNaN(num) && num > maxId) {
                maxId = num;
            }
        });
        return maxId + 1;
    } catch (e) {
        // Fallback: Scan Main Sheet if Backup fails
        var mainSS = SpreadsheetApp.getActiveSpreadsheet();
        var mainSheet = mainSS.getSheetByName("Customers");
        var lr = mainSheet.getLastRow();
        if (lr <= 1) return 1001;
        var mIds = mainSheet.getRange(2, 1, lr - 1, 1).getValues().flat();
        var mMax = 1000;
        mIds.forEach(id => {
            var num = parseInt(id);
            if (!isNaN(num) && num > mMax) {
                mMax = num;
            }
        });
        return mMax + 1;
    }
}
// --- CUSTOMERS ---
function getCustomers() {
    const ss = SpreadsheetApp.openById(SPREADSHEET_ID);
    const custSheet = ss.getSheetByName("Customers");
    const histSheet = ss.getSheetByName("History");
    if (!custSheet) return ContentService.createTextOutput(JSON.stringify([])).setMimeType(ContentService.MimeType.JSON);
    const custData = custSheet.getDataRange().getValues();
    const histData = histSheet ? histSheet.getDataRange().getValues() : [];
    custData.shift();
    if (histData.length > 0) histData.shift();
    const historyMap = {};
    histData.forEach(row => {
        const cid = String(row[0]);
        if (!historyMap[cid]) historyMap[cid] = [];
        historyMap[cid].push({
            date: row[1],
            particulars: row[2],
            amount: row[3],
            status: row[4],
            paid_on: row[5] || ""
        });
    });
    const customers = custData.map(row => {
        let extra = {};
        try { extra = JSON.parse(row[10] || '{}'); } catch (e) { }
        let phonesRaw = String(row[2] || "");
        let phonesList = [];
        if (phonesRaw.trim() !== "") {
            phonesList = phonesRaw.split(',').map(p => p.trim());
        }
        const cid = String(row[0]);
        // Filter out rows with no ID or "NaN" IDs
        if (cid === "" || cid === "undefined" || cid === "NaN") return null;
        return {
            id: cid,
            name: row[1],
            phones: phonesList,
            location: row[3],
            postNo: row[4],
            address: row[5],
            macAddress: row[6],
            signal: row[7],
            balance: row[8],
            status: row[9],
            extraDetails: extra,
            history: historyMap[cid] || []
        };
    }).filter(c => c !== null);
    return ContentService.createTextOutput(JSON.stringify(customers)).setMimeType(ContentService.MimeType.JSON);
}

function saveCustomer(data, isCreate) {
    const ss = SpreadsheetApp.openById(SPREADSHEET_ID);
    const custSheet = ss.getSheetByName("Customers");
    let histSheet = ss.getSheetByName("History");

    if (!histSheet) {
        histSheet = ss.insertSheet("History");
    }

    let id = data.id != null ? String(data.id) : "";
    if (isCreate || id === "" || id === "NaN" || id === "null") {
        id = String(getNextId());
    }
    
    const extraDetails = JSON.stringify(data.extraDetails || {});
    const updatedAt = new Date().toISOString();
    let phonesStr = "";
    if (Array.isArray(data.phones)) {
        phonesStr = data.phones.join(", ");
    } else if (data.phones) {
        phonesStr = String(data.phones);
    }
    
    const custData = custSheet.getDataRange().getValues();
    let rowIndex = -1;
    if (!isCreate) {
        for (let i = 1; i < custData.length; i++) {
            if (String(custData[i][0]) === id) {
                rowIndex = i + 1;
                break;
            }
        }
    }
    
    const rowValues = [
        id, data.name || "", phonesStr, data.location || "",
        data.postNo || "", data.address || "", data.macAddress || "",
        data.signal || "", data.balance || "0", data.status || "Completed",
        extraDetails, updatedAt
    ];
    
    if (rowIndex > 0) {
        custSheet.getRange(rowIndex, 1, 1, rowValues.length).setValues([rowValues]);
    } else {
        custSheet.appendRow(rowValues);
    }

    // --- 🟢 BULLETPROOF HISTORY HANDLING 🟢 ---
    const allHist = histSheet.getDataRange().getValues();
    const newHistData = [];
    
    // GUARANTEE EXACTLY 6 COLUMNS TO PREVENT JAGGED ARRAYS
    const padRow = (row) => [
        row[0] != null ? row[0] : "",
        row[1] != null ? row[1] : "",
        row[2] != null ? row[2] : "",
        row[3] != null ? row[3] : "",
        row[4] != null ? row[4] : "",
        row[5] != null ? row[5] : ""
    ];

    if (allHist.length > 0 && String(allHist[0][0]).trim() !== "") {
        newHistData.push(padRow(allHist[0]));
    } else {
        newHistData.push(["Customer ID", "Date", "Particulars", "Amount", "Status", "Paid On"]);
    }
    
    for (let i = 1; i < allHist.length; i++) {
        if (allHist[i].length > 0 && String(allHist[i][0]) !== id && String(allHist[i][0]).trim() !== "") {
            newHistData.push(padRow(allHist[i]));
        }
    }
    
    if (data.history && Array.isArray(data.history) && data.history.length > 0) {
        data.history.forEach(h => {
            newHistData.push([
                id,
                h.date || "",
                h.particulars || "",
                h.amount || "0",
                h.status || "",
                h.paid_on || ""
            ]);
        });
    }
    
    if (newHistData.length > 0) {
        histSheet.clearContents();
        // FORCE the range to be exactly 6 columns wide to match our padded rows
        histSheet.getRange(1, 1, newHistData.length, 6).setValues(newHistData);
    }
    
    return ContentService.createTextOutput(JSON.stringify({ result: "success", id: id })).setMimeType(ContentService.MimeType.JSON);
}




function deleteCustomer(id) {
    const ss = SpreadsheetApp.openById(SPREADSHEET_ID);
    const custSheet = ss.getSheetByName("Customers");
    const histSheet = ss.getSheetByName("History");
    const custData = custSheet.getDataRange().getValues();
    for (let i = custData.length - 1; i >= 1; i--) {
        if (String(custData[i][0]) === String(id)) {
            custSheet.deleteRow(i + 1);
        }
    }
    // --- HISTORY HANDLING (MAIN SHEET) ---
    // User Requirement: Live Main Sheet SHOULD remove history on delete.
    const histData = histSheet.getDataRange().getValues();
    const newHistData = [];
    if (histData.length > 0) newHistData.push(histData[0]);
    let changed = false;
    for (let i = 1; i < histData.length; i++) {
        if (String(histData[i][0]) !== String(id)) {
            newHistData.push(histData[i]);
        } else {
            changed = true;
        }
    }
    if (changed) {
        histSheet.clearContents();
        if (newHistData.length > 0) {
            histSheet.getRange(1, 1, newHistData.length, newHistData[0].length).setValues(newHistData);
        }
    }
    return ContentService.createTextOutput(JSON.stringify({ result: "deleted" })).setMimeType(ContentService.MimeType.JSON);
}
// --- EMPLOYEES ---
function getEmployees() {
    const ss = SpreadsheetApp.openById(SPREADSHEET_ID);
    const sheet = ss.getSheetByName("Employees");
    if (!sheet) return ContentService.createTextOutput(JSON.stringify([])).setMimeType(ContentService.MimeType.JSON);
    const data = sheet.getDataRange().getValues();
    data.shift();
    const employees = data.map(row => {
        return {
            id: String(row[0]),
            employeeId: row[1],
            phoneNumber: row[2],
            password: row[3],
            role: row[4],
            englishName: row[5] || row[1],
            localName: row[5] || row[1],
            iconCode: 59389
        };
    }).filter(e => e.id !== "");
    return ContentService.createTextOutput(JSON.stringify(employees)).setMimeType(ContentService.MimeType.JSON);
}
function saveEmployee(data) {
    const ss = SpreadsheetApp.openById(SPREADSHEET_ID);
    let sheet = ss.getSheetByName("Employees");
    if (!sheet) {
        sheet = ss.insertSheet("Employees");
        sheet.appendRow(["id", "employee_id", "phone_number", "password", "role", "Name"]);
    }
    const id = String(data.id);
    const values = sheet.getDataRange().getValues();
    let rowIndex = -1;
    for (let i = 1; i < values.length; i++) {
        if (String(values[i][0]) === id) {
            rowIndex = i + 1;
            break;
        }
    }
    const rowValues = [
        id,
        data.employeeId,
        data.phoneNumber,
        data.password,
        data.role || 'employee',
        data.englishName
    ];
    if (rowIndex > 0) {
        sheet.getRange(rowIndex, 1, 1, rowValues.length).setValues([rowValues]);
    } else {
        sheet.appendRow(rowValues);
    }
    return ContentService.createTextOutput(JSON.stringify({ result: "success" })).setMimeType(ContentService.MimeType.JSON);
}
function deleteEmployee(id) {
    const ss = SpreadsheetApp.openById(SPREADSHEET_ID);
    const sheet = ss.getSheetByName("Employees");
    if (!sheet) return ContentService.createTextOutput(JSON.stringify({ error: "Sheet not found" })).setMimeType(ContentService.MimeType.JSON);
    const data = sheet.getDataRange().getValues();
    for (let i = data.length - 1; i >= 1; i--) {
        if (String(data[i][0]) === String(id)) {
            sheet.deleteRow(i + 1);
        }
    }
    return ContentService.createTextOutput(JSON.stringify({ result: "deleted" })).setMimeType(ContentService.MimeType.JSON);
}