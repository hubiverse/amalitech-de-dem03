-- KPI 1: Total Revenue (from Shipped or Delivered orders)
-- Total Revenue for each status (shipped or delivered)
SELECT status,
       to_char(SUM(amount) / 100.0, 'FM999,999,999,999,990.00') AS total_revenue_usd
FROM orders
WHERE status IN ('shipped', 'delivered')
GROUP BY status;


-- Total Revenue from Shipped and Delivered orders
SELECT to_char(SUM(amount) / 100.0, 'FM999,999,999,999,990.00')
           AS total_revenue_usd
FROM orders
WHERE status IN ('shipped', 'delivered');

-- KPI 2: Top 10 Customers by Total Spending
SELECT c.full_name,
       to_char(SUM(o.amount) / 100.0, 'FM999,999,999,999,990.00')
           AS total_spent_usd
FROM customers c
         JOIN orders o ON c.id = o.customer_id
GROUP BY c.id, c.full_name
ORDER BY total_spent_usd DESC
LIMIT 10;

-- KPI 3: Best-Selling Products (Top 5 by quantity)
SELECT p.name,
       SUM(oi.quantity) AS total_units_sold
FROM products p
         JOIN order_items oi ON p.id = oi.product_id
GROUP BY p.id, p.name
ORDER BY total_units_sold DESC
LIMIT 5;

-- KPI 4: Monthly Sales Trend
SELECT to_char(DATE_TRUNC('month', order_date), 'YYYY-MM')      AS sales_month,
       to_char(SUM(amount) / 100.0, 'FM999,999,999,999,990.00') AS monthly_revenue_usd
FROM orders
GROUP BY sales_month
ORDER BY sales_month DESC;


-- Analytical 1: Sales Rank by Category
-- Shows the #1 product in 'Electronics', #1 in 'Apparel', etc.
WITH product_revenue_by_cat AS (SELECT c.name                              AS category_name,
                                       p.name                              AS product_name,
                                       SUM(oi.quantity * oi.price) / 100.0 AS revenue
                                FROM categories c
                                         JOIN product_categories pc ON c.id = pc.category_id
                                         JOIN products p ON pc.product_id = p.id
                                         JOIN order_items oi ON p.id = oi.product_id
                                GROUP BY c.name, p.name)
SELECT category_name,
       product_name,
       revenue,
       DENSE_RANK() OVER (PARTITION BY category_name ORDER BY revenue DESC) as sales_rank
FROM product_revenue_by_cat;

-- Analytical 2: Customer Order Frequency
-- Shows the gap between the current order and the previous one
SELECT c.full_name,
       o.id                                                                            AS order_id,
       o.order_date                                                                    AS current_order_date,
       LAG(o.order_date) OVER (PARTITION BY c.id ORDER BY o.order_date)                AS previous_order_date,
       o.order_date - LAG(o.order_date) OVER (PARTITION BY c.id ORDER BY o.order_date) AS time_since_last_order
FROM customers c
         JOIN orders o ON c.id = o.customer_id
ORDER BY c.full_name, o.order_date;


-- Performance Optimization 1: Create a Customer Sales Summary View
CREATE OR REPLACE VIEW customer_sales_summary AS
SELECT c.id                  AS customer_id,
       c.full_name,
       c.email,
       COUNT(o.id)           AS total_orders,
       SUM(o.amount) / 100.0 AS total_spent_usd,
       MAX(o.order_date)     AS last_order_date
FROM customers c
         LEFT JOIN orders o ON c.id = o.customer_id
GROUP BY c.id, c.full_name, c.email;

-- querying:
SELECT *
FROM customer_sales_summary
WHERE total_spent_usd > 500_000
ORDER BY total_spent_usd DESC;

-- Performance Optimization 1: Create a Stored Procedure for New Orders
CREATE OR REPLACE PROCEDURE process_new_order(
    p_customer_id INTEGER,
    p_product_id INTEGER,
    p_quantity INTEGER
)
    LANGUAGE plpgsql
AS
$$
DECLARE
    v_product_price   BIGINT;
    v_total_amount    BIGINT;
    v_address_id      INTEGER;
    v_order_id        INTEGER;
    v_stock_available INTEGER;
BEGIN
    -- 1. Validate Input Quantity
    IF p_quantity <= 0 THEN
        RAISE EXCEPTION 'Quantity must be greater than zero.';
    END IF;

    -- 2. Lookup Product Price and check if active
    SELECT price
    INTO v_product_price
    FROM products
    WHERE id = p_product_id
      AND is_active = true;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Product ID % does not exist or is inactive.', p_product_id;
    END IF;

    -- 3. Lookup Default Shipping Address
    SELECT id
    INTO v_address_id
    FROM addresses
    WHERE customer_id = p_customer_id
      AND is_default = true
    LIMIT 1;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Customer ID % has no default shipping address.', p_customer_id;
    END IF;

    -- 4. Inventory Check & Row Lock
    -- Using FOR UPDATE locks the row to prevent "race conditions" where
    -- two orders buy the last item at the exact same millisecond.
    SELECT quantity
    INTO v_stock_available
    FROM inventory
    WHERE product_id = p_product_id
        FOR UPDATE;

    IF v_stock_available < p_quantity THEN
        RAISE EXCEPTION 'Insufficient stock. Requested: %, Available: %', p_quantity, v_stock_available;
    END IF;

    -- 5. Calculate Total
    v_total_amount := v_product_price * p_quantity;

    -- 6. Update Inventory (Reduction)
    UPDATE inventory
    SET quantity = quantity - p_quantity
    WHERE product_id = p_product_id;

    -- 7. Create Order Header
    INSERT INTO orders (customer_id, address_id, amount, status)
    VALUES (p_customer_id, v_address_id, v_total_amount, 'pending')
    RETURNING id INTO v_order_id;

    -- 8. Create Order Item record
    INSERT INTO order_items (order_id, product_id, quantity, price)
    VALUES (v_order_id, p_product_id, p_quantity, v_product_price);

    -- Log success
    RAISE NOTICE 'Order % successfully created for Customer %', v_order_id, p_customer_id;

EXCEPTION
    WHEN OTHERS THEN
        RAISE NOTICE 'Transaction Failed: %', SQLERRM;
        RAISE;
END;
$$;

-- Test the stored procedure. UNCOMMENT the line below to test.
-- CALL process_new_order(1, 1, 2);

-- Check results
-- SELECT *
-- FROM orders
-- ORDER BY id DESC
-- LIMIT 1;
-- SELECT *
-- FROM inventory
-- WHERE product_id = 1;

-- Should return: "Insufficient stock. Requested: 99999, Available: [X]"
-- CALL process_new_order(1, 1, 99999);

-- Should return: "Customer ID 1 has no default shipping address."
-- UPDATE addresses
-- SET is_default = false
-- WHERE customer_id = 1;
-- CALL process_new_order(1, 1, 1);