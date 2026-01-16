const mysql = require('mysql2');

// Create the connection pool. The pool allows executing queries.
const pool = mysql.createPool({
    host: 'localhost',
    user: 'root',
    password: '', // Default XAMPP password is empty
    database: 'application_table', // User specified DB name
    waitForConnections: true,
    connectionLimit: 10,
    queueLimit: 0,
    multipleStatements: true // Enable multiple statements so we can run transactions or batch queries
});

// Test the connection
pool.getConnection((err, connection) => {
    if (err) {
        if (err.code === 'PROTOCOL_CONNECTION_LOST') {
            console.error('Database connection was closed.');
        }
        if (err.code === 'ER_CON_COUNT_ERROR') {
            console.error('Database has too many connections.');
        }
        if (err.code === 'ECONNREFUSED') {
            console.error('Database connection was refused.');
        }
        if (err.code === 'ER_BAD_DB_ERROR') {
            console.error('Database application_table not found. Please create it in phpMyAdmin.');
        }
    } else {
        console.log('Connected to MySQL database: application_table');
    }
    if (connection) connection.release();
});

// Promisify for easier async/await usage
const promisePool = pool.promise();

module.exports = promisePool;
