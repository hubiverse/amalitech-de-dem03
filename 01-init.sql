-- This SQL script initializes the database schema for an inventory management system.

-- Drop existing tables if they exist for a clean start
DROP TABLE IF EXISTS customers CASCADE;
DROP TABLE IF EXISTS addresses CASCADE;
DROP TABLE IF EXISTS categories CASCADE;
DROP TABLE IF EXISTS products CASCADE;
DROP TABLE IF EXISTS product_categories CASCADE;
DROP TABLE IF EXISTS inventory CASCADE;
DROP TABLE IF EXISTS orders CASCADE;
DROP TABLE IF EXISTS order_items CASCADE;
DROP TYPE IF EXISTS order_status_type;

-- Set up Custom Types
CREATE TYPE order_status_type AS ENUM ('pending', 'shipped', 'delivered', 'cancelled');

-- Customers Table
CREATE TABLE customers
(
    id         INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    full_name  TEXT        NOT NULL,
    email      TEXT UNIQUE NOT NULL,
    phone      TEXT,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    updated_at TIMESTAMPTZ DEFAULT NOW(),
    CONSTRAINT ck_is_email_and_lowercase CHECK (
        email = LOWER(email) AND
        email ~* '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$'
        )
);

-- Addresses Table
CREATE TABLE addresses
(
    id           INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_id  INTEGER NOT NULL REFERENCES customers (id) ON DELETE CASCADE,
    address_line TEXT    NOT NULL,
    is_default   BOOLEAN     DEFAULT FALSE,
    created_at   TIMESTAMPTZ DEFAULT NOW()
);

-- Categories Table
CREATE TABLE categories
(
    id         INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name       TEXT UNIQUE NOT NULL,
    is_active  BOOLEAN     DEFAULT TRUE,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

-- Products Table
CREATE TABLE products
(
    id         INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name       TEXT   NOT NULL,
    price      BIGINT NOT NULL, -- Stored in cents
    is_active  BOOLEAN     DEFAULT TRUE,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    updated_at TIMESTAMPTZ DEFAULT NOW(),
    CONSTRAINT ck_price_positive CHECK (price >= 0)
);

-- Product-Categories
CREATE TABLE product_categories
(
    product_id  INTEGER NOT NULL REFERENCES products (id) ON DELETE CASCADE,
    category_id INTEGER NOT NULL REFERENCES categories (id) ON DELETE CASCADE,
    PRIMARY KEY (product_id, category_id)
);

-- Inventory Table
CREATE TABLE inventory
(
    id         INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    product_id INTEGER UNIQUE NOT NULL REFERENCES products (id) ON DELETE CASCADE,
    quantity   INTEGER        NOT NULL DEFAULT 0,
    updated_at TIMESTAMPTZ             DEFAULT NOW(),
    CONSTRAINT ck_quantity_positive CHECK (quantity >= 0)
);

-- Orders Table
CREATE TABLE orders
(
    id          INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_id INTEGER     NOT NULL REFERENCES customers (id),
    address_id  INTEGER     REFERENCES addresses (id) ON DELETE SET NULL,
    order_date  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    amount      BIGINT      NOT NULL, -- Total amount in cents
    status      order_status_type    DEFAULT 'pending',
    updated_at  TIMESTAMPTZ          DEFAULT NOW(),
    CONSTRAINT ck_amount_positive CHECK (amount >= 0)
);

-- Order Items Table
CREATE TABLE order_items
(
    id         INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id   INTEGER NOT NULL REFERENCES orders (id) ON DELETE CASCADE,
    product_id INTEGER NOT NULL REFERENCES products (id),
    quantity   INTEGER NOT NULL,
    price      BIGINT  NOT NULL, -- Price snapshot at time of purchase in cents
    CONSTRAINT ck_price_positive CHECK (price >= 0),
    CONSTRAINT ck_quantity_more_than_zero CHECK (quantity > 0),
    CONSTRAINT unique_product_per_order UNIQUE (order_id, product_id)
);

-- New Types for Auditing
CREATE TYPE inventory_change_type AS ENUM ('order', 'replenishment', 'adjustment', 'return');

-- New Table: Inventory Logs (The Ledger)
CREATE TABLE inventory_logs
(
    id            INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    product_id    INTEGER               NOT NULL REFERENCES products (id),
    change_amount INTEGER               NOT NULL, -- e.g., -5 for sale, +20 for restock
    balance_after INTEGER               NOT NULL,
    change_type   inventory_change_type NOT NULL,
    reference_id  INTEGER,                        -- Stores order_id or batch_id
    created_at    TIMESTAMPTZ DEFAULT NOW()
);

-- New Table: Bulk Discount Rules

CREATE TABLE discount_rules
(
    id               INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    category_id      INTEGER REFERENCES categories (id) ON DELETE CASCADE,
    min_quantity     INTEGER NOT NULL CHECK (min_quantity > 0),
    discount_percent INTEGER NOT NULL CHECK (discount_percent BETWEEN 0 AND 100),
    is_active        BOOLEAN     DEFAULT TRUE,
    created_at       TIMESTAMPTZ DEFAULT NOW(),
    CONSTRAINT unique_rule_threshold UNIQUE (category_id, min_quantity)
);



-- Set up Audit Trigger Function
-- This ensures the updated_at column is managed by the database automatically
CREATE OR REPLACE FUNCTION trigger_set_timestamp()
    RETURNS TRIGGER AS
$$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Apply Audit Triggers
-- Automates the 'updated_at' field for relevant tables
CREATE TRIGGER set_timestamp_customers
    BEFORE UPDATE
    ON customers
    FOR EACH ROW
EXECUTE PROCEDURE trigger_set_timestamp();

CREATE TRIGGER set_timestamp_products
    BEFORE UPDATE
    ON products
    FOR EACH ROW
EXECUTE PROCEDURE trigger_set_timestamp();

CREATE TRIGGER set_timestamp_inventory
    BEFORE UPDATE
    ON inventory
    FOR EACH ROW
EXECUTE PROCEDURE trigger_set_timestamp();

CREATE TRIGGER set_timestamp_orders
    BEFORE UPDATE
    ON orders
    FOR EACH ROW
EXECUTE PROCEDURE trigger_set_timestamp();

-- Indexing for Search & Performance
CREATE INDEX idx_products_is_active ON products (is_active);
CREATE INDEX idx_orders_customer_id ON orders (customer_id);
CREATE INDEX idx_order_items_order_id ON order_items (order_id);
