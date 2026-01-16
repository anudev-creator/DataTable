-- DB name application_table

CREATE TABLE customers (
    db_id SERIAL PRIMARY KEY,        -- Internal DB ID (Foreign Key reference)
    customer_id VARCHAR(50) UNIQUE,  -- Business ID (e.g., '1001', 'IMP-123')
    name VARCHAR(255) NOT NULL,
    phone VARCHAR(50),
    address TEXT,
    balance DECIMAL(15, 2) DEFAULT 0.00,
    status VARCHAR(20) DEFAULT 'Completed',
    
    -- Flattened Extra Details
    post_no VARCHAR(50),
    work_phone VARCHAR(50),
    mac_address VARCHAR(100),
    signal_strength VARCHAR(50),
    
    -- Extra Details JSON
    extra_details JSONB, 
    
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);
-- 2. Billing History Table
CREATE TABLE billing_history (
    id SERIAL PRIMARY KEY,
    customer_db_id INTEGER NOT NULL, -- Links to customers.db_id
    
    date VARCHAR(20),
    particulars TEXT,
    amount DECIMAL(15, 2),
    type VARCHAR(20),
    paid_on VARCHAR(20),
    
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    
    FOREIGN KEY (customer_db_id) REFERENCES customers(db_id) ON DELETE CASCADE
);
-- Indexes
CREATE INDEX idx_customers_customer_id ON customers(customer_id);
CREATE INDEX idx_customers_phone ON customers(phone);
CREATE INDEX idx_history_customer_db_id ON billing_history(customer_db_id);