# Inventory and Order Management System

## Quick Start

### 1. Prerequisites
- [Docker](https://www.docker.com/get-started) and [Docker Compose](https://docs.docker.com/compose/install/) installed on your machine.

### 2. Launch the Database
Run the following command from the root directory:
```bash
docker-compose up -d
```

**What happens next?**
1.  **Container Setup:** A PostgreSQL 18 instance is created.
2.  **Schema Creation:** `01-init.sql` automatically runs to build all tables, types, and audit triggers.
3.  **Data Seeding:** `02-seed.sql` runs immediately after, loading the CSV files from the `/data` folder into staging 
    tables and normalizing them into the production schema.

### 3. Verify the Data
You can connect to the database using any SQL client  or via the terminal:
- **Host:** `localhost`
- **Port:** `5432`
- **User:** `admin`
- **Password:** `password123`
- **Database:** `inventory_management`

---

## Project Structure

```text
.
├── 01-init.sql          # DDL: Schema, Constraints, Triggers, and Enums
├── 02-seed.sql          # DML: ETL logic to ingest and normalize CSV data
├── 03-querying.sql      # KPIs, Window Functions, Views, and Stored Procedures
├── data/                # Raw CSV source files
│   ├── raw_customers.csv
│   ├── raw_products.csv
│   ├── raw_orders.csv
│   └── raw_order_items.csv
├── docs/                # Database documentation (ERD & DBML)
├── docker-compose.yml   # Infrastructure as Code
└── test_schema.sql      # Manual sanity tests for constraints
```

---

## Sample Data
To generate sample data, `cd` into the `generator` directory and follow the following steps:
1. Install Node.js >= 24
2. Run `npm install` to install dependencies
3. Run `node faker.ts` to generate 50,000 orders and 200 customers. 
4. Check the `data` folder for the generated CSV files.
5. Run `docker-compose up -d` to load the data into the database. Database initialization will create the tables and seed the data.
6. Change the variables in `faker.ts` to generate more or less data as needed.

## Architectural Decisions

### 1. Financial Precision
All prices and order amounts are stored as `BIGINT` representing **cents** (e.g., `$10.50` is stored as `1050`). 
This prevents floating-point rounding errors common in financial applications.

### 2. Data Integrity & Constraints
- **Unique Product per Order:** A composite unique constraint on `order_items` prevents duplicate rows for the 
	same product in a single order, using an `UPSERT` (On Conflict) strategy for updates.
- **Inventory Protection:** `CHECK` constraints ensure that stock levels and prices can never be negative.
- **Email Validation:** A regex constraint ensures emails follow standard formatting and are stored in lowercase.

### 3. Scalable Categorization
Products and Categories share a **Many-to-Many** relationship via a bridge table, allowing products to appear in 
multiple storefront categories simultaneously.

### 4. Automatic Auditing
Every core table includes `created_at` and `updated_at` timestamps. A PostgreSQL **Trigger Function** automatically 
updates the `updated_at` column whenever a record is modified.

---

## Business Intelligence (KPIs)

The `03-querying.sql` file contains pre-written queries for:
*   **Total Revenue:** Formatted currency reporting for shipped/delivered orders.
*   **Customer Analytics:** Top 10 spending customers and order frequency (using `LAG` window functions).
*   **Inventory Trends:** Best-selling products by volume.
*   **Category Performance:** Product ranking within individual categories using `DENSE_RANK()`.

---

## Stored Procedures

### `process_new_order`
The system includes a robust stored procedure to handle new transactions.
- **Validates** stock availability.
- **Locks** the inventory row to prevent race conditions during high-traffic sales.
- **Snapshots** the current product price into the order history.
- **Atomicity:** Uses a transaction to ensure that if any step fails (e.g., insufficient stock), 
  no records are created and inventory is not reduced.
- **Multiplers:** Allows for multiple items to be ordered at once.

**Usage:**
```sql

call process_new_order(
        1,
        '[{"id": 1, "qty": 2}, {"id": 5, "qty": 10}]'::jsonb
     );
```

---



## Troubleshooting
If the `init` or `seed` scripts do not appear to have run:
1. Run `docker-compose down -v` (This deletes the volume to force a fresh initialization).
2. Run `docker-compose up -d`.
3. Check logs: `docker-compose logs -f`.