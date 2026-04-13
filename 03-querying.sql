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

-- Querying: show all customers with total spent over $500,000
SELECT *
FROM customer_sales_summary
WHERE total_spent_usd > 500_000
ORDER BY total_spent_usd DESC;

-- New View: Improved Customer Summary with Tiering Logic
CREATE OR REPLACE VIEW customer_sales_summary_tier AS
WITH customer_stats AS (SELECT c.id,
                               c.full_name,
                               SUM(o.amount) / 100.0 AS total_spent
                        FROM customers c
                                 LEFT JOIN orders o ON c.id = o.customer_id
                        GROUP BY c.id, c.full_name)
SELECT *,
       CASE
           WHEN total_spent >= 4_000_000 THEN 'Gold'
           WHEN total_spent >= 3_500_000 THEN 'Silver'
           ELSE 'Bronze'
           END AS loyalty_tier
FROM customer_stats;

-- Querying: show all customers with total spent tiers
SELECT *
FROM customer_sales_summary_tier
ORDER BY total_spent DESC;

-- New View: Low Stock Alerts
CREATE OR REPLACE VIEW low_stock_alerts AS
SELECT p.id       AS product_id,
       p.name     AS product_name,
       i.quantity AS current_stock,
       CASE
           WHEN i.quantity = 0 THEN 'OUT OF STOCK'
           WHEN i.quantity < 10 THEN 'CRITICAL'
           ELSE 'LOW'
           END    AS status
FROM products p
         JOIN inventory i ON p.id = i.product_id
WHERE i.quantity < 20;


SELECT *
FROM low_stock_alerts;

-- Performance Optimization 1: Create a Stored Procedure for New Orders

CREATE OR REPLACE PROCEDURE process_new_order(
    p_customer_id INTEGER,
    p_items JSONB -- Expected format: [{"id": 1, "qty": 2}, {"id": 5, "qty": 1}]
)
    LANGUAGE plpgsql
AS
$$
DECLARE
    v_order_id           INTEGER;
    v_address_id         INTEGER;
    v_total_order_amount BIGINT := 0;

    -- Variables for the loop
    v_item               RECORD;
    v_base_price         BIGINT;
    v_discount_percent   INTEGER;
    v_final_price        BIGINT;
    v_stock_before       INTEGER;
    v_stock_after        INTEGER;
BEGIN
    -- 1. Initial Validation: Check if JSON array is empty
    IF jsonb_array_length(p_items) = 0 THEN
        RAISE EXCEPTION 'Order must contain at least one item.';
    END IF;

    -- 2. Lookup Default Shipping Address
    SELECT id
    INTO v_address_id
    FROM addresses
    WHERE customer_id = p_customer_id
      AND is_default = true
    LIMIT 1;

    IF v_address_id IS NULL THEN
        RAISE EXCEPTION 'Customer ID % has no default shipping address.', p_customer_id;
    END IF;

    -- 3. Create the Order Header first (with 0 amount, updated later)
    INSERT INTO orders (customer_id, address_id, amount, status)
    VALUES (p_customer_id, v_address_id, 0, 'pending')
    RETURNING id INTO v_order_id;

    -- 4. Loop through the JSON items
    -- jsonb_to_recordset turns the JSON array into a table we can iterate
    FOR v_item IN SELECT * FROM jsonb_to_recordset(p_items) AS x(id INT, qty INT)
        LOOP
            -- Inventory Lock & Check
            SELECT quantity
            INTO v_stock_before
            FROM inventory
            WHERE product_id = v_item.id FOR UPDATE;

            IF v_stock_before IS NULL OR v_stock_before < v_item.qty THEN
                RAISE EXCEPTION 'Insufficient stock for Product ID %. Available: %', v_item.id, COALESCE(v_stock_before, 0);
            END IF;

            -- Price & Category/Global Discount Logic
            SELECT price INTO v_base_price FROM products WHERE id = v_item.id AND is_active = true;
            IF NOT FOUND THEN RAISE EXCEPTION 'Product ID % not found or inactive.', v_item.id; END IF;

            SELECT COALESCE(MAX(dr.discount_percent), 0)
            INTO v_discount_percent
            FROM discount_rules dr
            WHERE dr.is_active = true
              AND v_item.qty >= dr.min_quantity
              AND (
                dr.category_id IS NULL
                    OR dr.category_id IN (SELECT category_id FROM product_categories WHERE product_id = v_item.id)
                );

            v_final_price := v_base_price * (1 - (v_discount_percent / 100.0));

            -- Update Running Order Total
            v_total_order_amount := v_total_order_amount + (v_final_price * v_item.qty);

            --  Update Inventory
            v_stock_after := v_stock_before - v_item.qty;
            UPDATE inventory SET quantity = v_stock_after WHERE product_id = v_item.id;

            -- Create Order Item record
            INSERT INTO order_items (order_id, product_id, quantity, price)
            VALUES (v_order_id, v_item.id, v_item.qty, v_final_price);

            -- Audit Log entry for this specific movement
            INSERT INTO inventory_logs (product_id, change_amount, balance_after, change_type, reference_id)
            VALUES (
                    v_item.id,
                    -v_item.qty,
                    v_stock_after,
                    'order',
                    v_order_id
                   );

        END LOOP;

    -- 5. Final Step: Update the Order Header with the calculated total
    UPDATE orders SET amount = v_total_order_amount WHERE id = v_order_id;

    RAISE NOTICE 'Order % successfully created with total amount: %', v_order_id, v_total_order_amount;

EXCEPTION
    WHEN OTHERS THEN
        -- Any error inside the loop or logic will trigger a full rollback
        RAISE NOTICE 'Order Processing Failed: %', SQLERRM;
        RAISE;
END;
$$;


-- Placing an order for:
-- 2 units of Product #1
-- 10 units of Product #5 (which might trigger a category discount)
call process_new_order(
        1,
        '[{"id": 1, "qty": 2}, {"id": 5, "qty": 10}]'::jsonb
     );