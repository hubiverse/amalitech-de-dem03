-- Drop Staging Tables
DROP TABLE IF EXISTS
    staging_customers,
    staging_products,
    staging_orders,
    staging_order_items;

-- 02-seed.sql

-- 1. Create Staging Tables
CREATE TEMP TABLE stage_customers
(
    name  TEXT,
    email TEXT,
    phone TEXT,
    addr  TEXT
);
CREATE TEMP TABLE stage_products
(
    id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name       TEXT,
    price      BIGINT,
    categories TEXT,
    quantity   INTEGER
);
CREATE TEMP TABLE stage_orders
(
    email  TEXT,
    o_date TIMESTAMPTZ,
    status order_status_type,
    csv_id INTEGER
);
CREATE TEMP TABLE stage_items
(
    order_csv_id INTEGER,
    p_name       TEXT,
    qty          INTEGER
);

-- 2. COPY from CSVs (mounted in Docker)
COPY stage_customers FROM '/data/raw_customers.csv' WITH (FORMAT csv, HEADER true);
COPY stage_products (name, price, categories, quantity) FROM '/data/raw_products.csv' WITH (FORMAT csv, HEADER true);
COPY stage_orders FROM '/data/raw_orders.csv' WITH (FORMAT csv, HEADER true);
COPY stage_items FROM '/data/raw_order_items.csv' WITH (FORMAT csv, HEADER true);

-- 3. Core Tables Ingestion
INSERT INTO categories (name)
SELECT DISTINCT unnest(string_to_array(categories, '|'))
FROM stage_products;

INSERT INTO customers (full_name, email, phone)
SELECT name, email, phone
FROM stage_customers;

INSERT INTO addresses (customer_id, address_line, is_default)
SELECT c.id, s.addr, true
FROM stage_customers s
         JOIN customers c ON s.email = c.email;

INSERT INTO products (name, price)
SELECT name, price
FROM stage_products;

INSERT INTO product_categories (product_id, category_id)
SELECT p.id, c.id
FROM stage_products s
         CROSS JOIN LATERAL unnest(string_to_array(s.categories, '|')) AS cat_name
         JOIN products p ON s.name = p.name
         JOIN categories c ON c.name = cat_name;

INSERT INTO inventory (product_id, quantity)
SELECT p.id, s.quantity
FROM stage_products s
         JOIN products p ON s.id = p.id;

-- 4. Orders Ingestion (Temporary ID Matching)
-- Add a temporary column to orders to track which CSV row it came from
ALTER TABLE orders
    ADD COLUMN temp_csv_id INTEGER;

INSERT INTO orders (customer_id, address_id, order_date, status, amount, temp_csv_id)
SELECT c.id,
       a.id,
       s.o_date,
       s.status,
       0,
       s.csv_id
FROM stage_orders s
         JOIN customers c ON s.email = c.email
         JOIN addresses a ON a.customer_id = c.id AND a.is_default = true;

-- 5. Items Ingestion (Aggregated Upsert)
INSERT INTO order_items (order_id, product_id, quantity, price)
SELECT o.id,
       p.id,
       SUM(si.qty) as total_qty, -- Pre-sum duplicates found in staging
       p.price
FROM stage_items si
         JOIN orders o ON si.order_csv_id = o.temp_csv_id
         JOIN products p ON si.p_name = p.name
GROUP BY o.id, p.id, p.price -- Grouping ensures unique pairs per order
ON CONFLICT (order_id, product_id)
    DO UPDATE SET quantity = order_items.quantity + EXCLUDED.quantity;


-- 6. Financial Sync & Cleanup
UPDATE orders o
SET amount = sub.total
FROM (SELECT order_id, SUM(quantity * price) as total
      FROM order_items
      GROUP BY order_id) sub
WHERE o.id = sub.order_id;

ALTER TABLE orders
    DROP COLUMN temp_csv_id;

-- Global Rule: 5% off everything if you buy 20+
INSERT INTO discount_rules (category_id, min_quantity, discount_percent)
VALUES (NULL, 20, 5);

-- Category-Specific: 20% off ID: 1 if you buy 5+
INSERT INTO discount_rules (category_id, min_quantity, discount_percent)
VALUES (1, 5, 20);

-- Category-Specific: 10% off ID: 3 if you buy 10+
INSERT INTO discount_rules (category_id, min_quantity, discount_percent)
VALUES (3, 10, 10);