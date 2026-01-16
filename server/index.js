const express = require('express');
const cors = require('cors');
const bodyParser = require('body-parser');
const db = require('./db');

const app = express();
const PORT = 3000;

// Middleware
app.use(cors());
app.use(bodyParser.json({ limit: '50mb' }));
app.use(bodyParser.urlencoded({ limit: '50mb', extended: true }));

// Initialize DB Settings
(async () => {
    try {
        const connection = await db.getConnection();
        await connection.query("SET GLOBAL max_allowed_packet=67108864"); // 64MB

        // Ensure sync_logs table exists
        await connection.query(`
            CREATE TABLE IF NOT EXISTS sync_logs (
                id INT AUTO_INCREMENT PRIMARY KEY,
                type VARCHAR(20),
                status VARCHAR(20),
                message TEXT,
                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            )
        `);
        console.log("Verified sync_logs table exists.");

        connection.release();
        console.log("MySQL max_allowed_packet set to 64MB");
    } catch (err) {
        console.error("Warning: DB Init Error:", err.message);
    }
})();

// --- ROUTES ---

// 1. GET ALL CUSTOMERS
app.get('/customers', async (req, res) => {
    console.log(`[GET] /customers Request received.`);
    try {
        // Fetch all customers
        const [customers] = await db.query("SELECT * FROM customers");
        console.log(`[GET] Fetched ${customers.length} customers.`);

        // Fetch all history (optimized to fetch all at once rather than N+1 queries)
        const [historyRows] = await db.query("SELECT * FROM billing_history ORDER BY date DESC");
        console.log(`[GET] Fetched ${historyRows.length} history rows.`);

        // Group history by customer_id (linking via customer_db_id or customer_id?)
        // Schema says: customer_db_id LINKS TO customers.db_id.
        // Let's create a map for O(1) lookup
        const historyMap = {};
        historyRows.forEach(row => {
            if (!historyMap[row.customer_db_id]) {
                historyMap[row.customer_db_id] = [];
            }
            historyMap[row.customer_db_id].push({
                date: row.date,
                particulars: row.particulars,
                amount: row.amount,
                status: row.type, // Map 'type' from DB to 'status' for Client
                paid_on: row.paid_on
            });
        });

        // Merge data
        const result = customers.map(c => {
            let extra = {};
            try {
                if (typeof c.extra_details === 'string') {
                    extra = JSON.parse(c.extra_details);
                } else if (typeof c.extra_details === 'object' && c.extra_details !== null) {
                    extra = c.extra_details;
                }
            } catch (e) {
                console.error("JSON Parse Error for Customer " + c.customer_id, e);
            }

            return {
                id: c.customer_id,
                name: c.name,
                phone: c.phone,
                address: c.address,
                balance: c.balance,
                status: c.status,
                extraDetails: {
                    "Post No": c.post_no,
                    "Work Phone": c.work_phone,
                    "Mac Address": c.mac_address,
                    "Signal": c.signal_strength,
                    ...extra
                },
                // Filter: Include Paid items OR Pending items that are <= Today (Arrears)
                history: (historyMap[c.db_id] || []).filter(h => {
                    const hasPaidDate = h.paid_on && h.paid_on !== 'null';
                    const isPending = (h.status === 'Pending' || h.type === 'Pending');

                    if (hasPaidDate) return true;

                    // Allow Pending if it's not a future projection
                    if (isPending) {
                        const itemDate = new Date(h.date);
                        itemDate.setHours(0, 0, 0, 0);
                        const today = new Date();
                        today.setHours(0, 0, 0, 0);
                        return itemDate <= today;
                    }

                    return false;
                })
            };
        });

        console.log(`[GET] Sending ${result.length} customers to client.`);
        res.json(result);
    } catch (err) {
        console.error("[GET] ERROR:", err);
        res.status(500).json({ "error": err.message });
    }
});

// 2. CREATE CUSTOMER
app.post('/customers', async (req, res) => {
    const { id, name, phone, address, balance, status, extraDetails, history } = req.body;
    console.log(`[POST] /customers Request for ID: ${id}, Name: ${name}`);
    console.log("History");
    console.log(history);

    if (history) console.log(`[POST] History items count: ${history.length}`);

    // Flatten extra details
    const postNo = extraDetails?.["Post No"] || null;
    const workPhone = extraDetails?.["Work Phone"] || null;
    const macAddress = extraDetails?.["Mac Address"] || null;
    const signal = extraDetails?.["Signal"] || null;

    const connection = await db.getConnection();
    try {
        await connection.beginTransaction();

        // Insert Customer
        const [custResult] = await connection.query(
            `INSERT INTO customers (customer_id, name, phone, address, balance, status, post_no, work_phone, mac_address, signal_strength, extra_details) 
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
            [id, name, phone, address, balance || "0", status || "Completed", postNo, workPhone, macAddress, signal, JSON.stringify(extraDetails)]
        );

        const dbId = custResult.insertId;

        // Insert History
        if (history && history.length > 0) {
            // Filter: Only save records that have a valid paid_on date.
            // We ignore 'Pending' or 'Upcoming' ONLY IF they don't have a paid_on date.
            // If something is marked 'Pending' but has a paid_on date, we TRUST the date and save it.
            console.log(history)
            const validHistory = history.filter(h => {
                const itemStatus = h.status || h.type;
                const hasPaidDate = h.paid_on && h.paid_on !== 'null';

                // Keep if it has a paid date.
                if (hasPaidDate) return true;

                // Explicitly reject if no paid date
                console.log(`[POST] Filtering out history (No paid_on): ${JSON.stringify(h)}`);
                return false;
            });

            if (validHistory.length > 0) {
                console.log(`[POST] Inserting ${validHistory.length} valid history items.`);
                const historyValues = validHistory.map(h => [
                    dbId,
                    h.date,
                    h.particulars || h.plan,
                    h.amount,
                    h.type || h.status,
                    h.paid_on
                ]);
                await connection.query(
                    `INSERT INTO billing_history (customer_db_id, date, particulars, amount, type, paid_on) VALUES ?`,
                    [historyValues]
                );
            }
        }

        await connection.commit();
        console.log(`[POST] Successfully created customer ${id}`);
        res.json({ "message": "success", "id": id });
    } catch (err) {
        await connection.rollback();
        console.error(`[POST] ERROR:`, err);
        res.status(500).json({ "error": err.message });
    } finally {
        connection.release();
    }
});

// 3. UPDATE CUSTOMER
app.put('/customers/:id', async (req, res) => {
    const customerId = req.params.id; // accessing by string ID (e.g. "1001")
    console.log(`[PUT] /customers/${customerId} Request received.`);
    const { name, phone, address, balance, status, extraDetails, history } = req.body;

    console.log("History");
    console.log(history);

    // Flatten extra details
    const postNo = extraDetails?.["Post No"] || null;
    const workPhone = extraDetails?.["Work Phone"] || null;
    const macAddress = extraDetails?.["Mac Address"] || null;
    const signal = extraDetails?.["Signal"] || null;

    const connection = await db.getConnection();
    try {
        await connection.beginTransaction();

        // 1. Get internal DB ID
        const [rows] = await connection.query("SELECT db_id FROM customers WHERE customer_id = ?", [customerId]);
        if (rows.length === 0) {
            console.log(`[PUT] Customer ${customerId} not found.`);
            await connection.rollback();
            // Return 404 so client knows to Create (POST)
            return res.status(404).json({ "error": "Customer not found" });
        }
        const dbId = rows[0].db_id;

        // 2. Update Customer Fields
        await connection.query(
            `UPDATE customers SET 
             name = COALESCE(?, name), 
             phone = COALESCE(?, phone), 
             address = COALESCE(?, address), 
             balance = COALESCE(?, balance), 
             status = COALESCE(?, status),
             post_no = ?, 
             work_phone = ?, 
             mac_address = ?, 
             signal_strength = ?,
             extra_details = ?,
             updated_at = NOW()
             WHERE db_id = ?`,
            [name, phone, address, balance, status, postNo, workPhone, macAddress, signal, JSON.stringify(extraDetails), dbId]
        );

        // 3. Smart Merge History (Non-Destructive + Update)
        if (history && history.length > 0) {
            console.log(`[PUT] Processing ${history.length} history items for ${customerId}`);
            // Fetch existing history to compare
            const [existingHistory] = await connection.query(
                "SELECT id, date, particulars, amount, type, paid_on FROM billing_history WHERE customer_db_id = ?",
                [dbId]
            );

            // Map signature -> existing record
            // MATCHING STRATEGY: Date + Amount. 
            // We do NOT include status in signature, because status changes (Pending -> Paid).
            const existingMap = new Map();
            existingHistory.forEach(h => {
                const amt = parseFloat(h.amount).toFixed(2);
                const signature = `${h.date}|${amt}`; // Strict Date + Amount match
                existingMap.set(signature, h);
            });
            const newHistoryItems = [];
            const updates = [];
            const today = new Date();
            today.setHours(0, 0, 0, 0);

            for (const h of history) {
                const itemStatus = h.status || h.type;
                const hasPaidDate = h.paid_on && h.paid_on !== 'null';
                const itemDate = new Date(h.date);
                itemDate.setHours(0, 0, 0, 0);

                // --- FILTER LOGIC ---
                // We want to save:
                // 1. Any PAID item (essential history).
                // 2. Any PENDING item that is NOT in the future (Arrears).
                // We skip:
                // 3. Future Pending items (Projections).

                let shouldProcess = false;
                if (hasPaidDate) {
                    shouldProcess = true; // Always save paid history
                } else if (itemStatus === 'Pending') {
                    shouldProcess = true; // Save ALL Pending items (including future)
                } else {
                    // console.log(`[PUT] Skipping other status: ${itemStatus}`);
                }

                if (!shouldProcess) continue;

                // --- MATCHING & UPDATING ---
                const amt = parseFloat(h.amount).toFixed(2);
                const signature = `${h.date}|${amt}`; // Must match map key
                const existing = existingMap.get(signature);

                if (!existing) {
                    // INSERT
                    console.log(`[PUT] New Item (Insert): ${signature} [${itemStatus}]`);
                    newHistoryItems.push([
                        dbId,
                        h.date,
                        h.particulars || h.plan || 'Standard',
                        amt,
                        itemStatus,
                        h.paid_on
                    ]);
                } else {
                    // UPDATE
                    // CRITICAL FIX: Ensure 'Pending' NEVER overwrites a 'Paid' status or 'upcoming'
                    const existingIsPaid = existing.type !== 'Pending' && existing.type !== 'upcoming';
                    const newItemIsPending = itemStatus === 'Pending';

                    if (existingIsPaid && newItemIsPending) {
                        console.log(`[PUT] Protected: Ignored overwrite of Paid item ${existing.id} with Pending.`);
                        continue;
                    }

                    // Check if we need to upgrade status (Pending -> Paid) or update metadata
                    let needsUpdate = false;

                    if (existing.type !== itemStatus) {
                        console.log(`[PUT] Status Change Detected for ${h.date}: ${existing.type} -> ${itemStatus}`);
                        needsUpdate = true;
                    }

                    const existingPaid = (existing.paid_on === 'null' || !existing.paid_on) ? null : existing.paid_on;
                    const newPaid = (h.paid_on === 'null' || !h.paid_on) ? null : h.paid_on;

                    if (existingPaid !== newPaid) {
                        console.log(`[PUT] PaidOn Change Detected for ${h.date}: ${existingPaid} -> ${newPaid}`);
                        needsUpdate = true;
                    }

                    if (needsUpdate) {
                        updates.push(connection.query(
                            "UPDATE billing_history SET type = ?, paid_on = ? WHERE id = ?",
                            [itemStatus, h.paid_on, existing.id]
                        ));
                    }
                }
            }

            // Execute Inserts
            if (newHistoryItems.length > 0) {
                await connection.query(
                    `INSERT INTO billing_history (customer_db_id, date, particulars, amount, type, paid_on) VALUES ?`,
                    [newHistoryItems]
                );
            }

            // Execute Updates
            if (updates.length > 0) {
                await Promise.all(updates);
            }
        }

        await connection.commit();
        console.log(`[PUT] Successfully updated customer ${customerId}`);
        res.json({ "message": "success" });
    } catch (err) {
        await connection.rollback();
        console.error(`[PUT] ERROR:`, err);
        res.status(500).json({ "error": err.message });
    } finally {
        connection.release();
    }
});

// 4. DELETE CUSTOMER
app.delete('/customers/:id', async (req, res) => {
    try {
        // Deleting from customers table will cascade delete history due to FOREIGN KEY (if configured),
        // but let's be safe and rely on ID lookup.
        const [result] = await db.query('DELETE FROM customers WHERE customer_id = ?', [req.params.id]);

        if (result.affectedRows === 0) {
            res.status(404).json({ "error": "Customer not found" });
        } else {
            res.json({ "message": "deleted" });
        }
    } catch (err) {
        console.error(err);
        res.status(500).json({ "error": err.message });
    }
});

// 4. POST /sync-logs - Save Sync History
app.post('/sync-logs', async (req, res) => {
    try {
        const { type, status, message } = req.body;
        const query = "INSERT INTO sync_logs (type, status, message) VALUES (?, ?, ?)";
        await db.query(query, [type, status, message]);
        res.json({ success: true });
    } catch (err) {
        console.error("Log Error:", err);
        res.status(500).json({ error: err.message });
    }
});

// 5. GET /sync-logs - Fetch History
app.get('/sync-logs', async (req, res) => {
    try {
        const [rows] = await db.query("SELECT * FROM sync_logs ORDER BY created_at DESC LIMIT 50");
        res.json(rows);
    } catch (err) {
        res.status(500).json({ error: err.message });
    }
});

// Start Server
app.listen(PORT, () => {
    console.log(`Server running on http://localhost:${PORT}`);
});
