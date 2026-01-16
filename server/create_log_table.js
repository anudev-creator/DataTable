const db = require('./db');

async function createTable() {
    try {
        const query = `
            CREATE TABLE IF NOT EXISTS sync_logs (
                id INT AUTO_INCREMENT PRIMARY KEY,
                type VARCHAR(50),
                status VARCHAR(50),
                message TEXT,
                created_at DATETIME DEFAULT CURRENT_TIMESTAMP
            )
        `;
        await db.query(query);
        console.log("Table 'sync_logs' created successfully.");
        process.exit(0);
    } catch (err) {
        console.error("Error creating table:", err);
        process.exit(1);
    }
}

createTable();
