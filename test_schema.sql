-- Add a category
INSERT INTO categories (name)
VALUES ('Electronics')
RETURNING id;

-- Get categories
SELECT *
FROM categories
WHERE name = 'Electronics';

-- Add a customer
INSERT INTO customers (full_name, email, phone)
VALUES ('John Doe', 'john@example.com', '555-0101')
RETURNING id;

-- should FAIL (missing @ and .com)
INSERT INTO customers (full_name, email)
VALUES ('Bad Data', 'not_an_email');

-- should FAIL (missing domain extension)
INSERT INTO customers (full_name, email)
VALUES ('Bad Data', 'test@domain');

-- should FAIL (not lowercase)
INSERT INTO customers (full_name, email)
VALUES ('Bad Data', 'John@Example.com');

-- should SUCCEED
INSERT INTO customers (full_name, email)
VALUES ('Good Data', 'good@example.com');

-- Get customers
SELECT *
FROM customers
WHERE full_name = 'John Doe';

-- Query all customers
SELECT *
FROM customers;

-- Add an address for that customer (Assume ID 1)
INSERT INTO addresses (customer_id, address_line, is_default)
VALUES (1, '123 Main St, New York', true);

-- Get addresses for that customer
SELECT *
FROM addresses
WHERE customer_id = (SELECT id
                     FROM customers
                     WHERE full_name = 'John Doe');

-- Add a product (120000 cents = $1,200.00)
INSERT INTO products (name, price)
VALUES ('MacBook Pro', 120000)
RETURNING id;

-- Get products
SELECT *
FROM products
WHERE name = 'MacBook Pro';

-- Link product to category
INSERT INTO product_categories (product_id, category_id)
VALUES (1, 1);

-- Get products in category
SELECT *
FROM products
WHERE id IN (SELECT product_id
             FROM product_categories
             WHERE category_id = 1);

-- Join few tables
SELECT products.name, categories.name
FROM products
         JOIN product_categories ON products.id = product_categories.product_id
         JOIN categories ON product_categories.category_id = categories.id;

-- Set Inventory
INSERT INTO inventory (product_id, quantity)
VALUES (1, 50);

-- Get Inventory
SELECT *
FROM inventory
WHERE product_id = 1;

-- Join inventory with products
SELECT products.name, inventory.quantity
FROM products
         JOIN inventory ON products.id = inventory.product_id;


-- TEST A: Negative Price (Should fail with 'ck_price_positive')
INSERT INTO products (name, price)
VALUES ('Broken Tab', -500);

-- TEST B: Negative Inventory (Should fail with 'ck_quantity_positive')
UPDATE inventory
SET quantity = -10
WHERE product_id = 1;

-- TEST C: Duplicate Email (Should fail with Unique constraint)
INSERT INTO customers (full_name, email)
VALUES ('John Duplicate', 'john@example.com');


-- Check current timestamps for the product
SELECT name, created_at, updated_at
FROM products
WHERE id = 1;

-- Wait 2 seconds, then update the price
SELECT pg_sleep(2);
UPDATE products
SET price = 115000
WHERE id = 1;

-- Check again. 'updated_at' should now be LATER than 'created_at'
SELECT name, created_at, updated_at
FROM products
WHERE id = 1;


-- Add a second category
INSERT INTO categories (name)
VALUES ('Sale Items');

-- Link the MacBook (ID 1) to Sale Items (ID 2)
INSERT INTO product_categories (product_id, category_id)
VALUES (1, 2);

-- Query: Show me all categories for the MacBook
SELECT p.name, c.name as category_name
FROM products p
         JOIN product_categories pc ON p.id = pc.product_id
         JOIN categories c ON pc.category_id = c.id
WHERE p.id = 1;


-- "Delete" the product
UPDATE products
SET is_active = false
WHERE id = 1;

-- Query for the "Storefront" (Should return nothing)
SELECT *
FROM products
WHERE is_active = true;

-- Query for "Admin/Accounting" (Should still see it for old orders)
SELECT *
FROM products
WHERE id = 1;


-- Create the Order Header
INSERT INTO orders (customer_id, address_id, amount, status)
VALUES (1, 1, 115000, 'pending')
RETURNING id;


-- Get the Order Header
SELECT *
FROM orders;
-- WHERE id = 1;

-- Create the Order Item (Snapshotting the price)
INSERT INTO order_items (order_id, product_id, quantity, price)
VALUES (1, 1, 1, 115000);

-- Second insertion of the SAME product in the SAME order (Should FAIL)
INSERT INTO order_items (order_id, product_id, quantity, price)
VALUES (1, 1, 2, 115000);

-- Get the Order Item
SELECT *
FROM order_items
