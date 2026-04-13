import { faker } from "@faker-js/faker";
import * as fs from "fs";

const writeCsv = (filename: string, header: string, rows: string[]) => {
    fs.writeFileSync("../data/" + filename, header + "\n" + rows.join("\n"));
};

// Config
const CUSTOMER_COUNT = 200;
const PRODUCT_COUNT = 200;
const ORDER_COUNT = 50000;

// Weighted status probability (cancelled low)
const statusWeights = [
    { status: "pending", weight: 0.15 },
    { status: "shipped", weight: 0.25 },
    { status: "delivered", weight: 0.57 },
    { status: "cancelled", weight: 0.03 },
];

const pickWeightedStatus = () => {
    const r = Math.random();
    let sum = 0;
    for (const { status, weight } of statusWeights) {
        sum += weight;
        if (r <= sum) return status;
    }
    return "delivered";
};

// Expanded categories
const categories = [
    "Electronics",
    "Mobile",
    "Computers",
    "Accessories",
    "Apparel",
    "Shoes",
    "Beauty",
    "Health",
    "Books",
    "Office",
    "Home",
    "Kitchen",
    "Garden",
    "Sports",
    "Outdoors",
    "Toys",
    "Games",
    "Baby",
    "Automotive",
    "Tools",
    "Music",
    "Movies",
    "Groceries",
    "Luxury",
    "Sale",
    "New Arrivals",
];

// 1. Customers
const customers = Array.from({ length: CUSTOMER_COUNT }).map(() => {
    return `${faker.person.fullName()},${faker.internet.email().toLowerCase()},${faker.phone.number()},${faker.location.streetAddress()}`;
});

writeCsv("raw_customers.csv", "full_name,email,phone,address_line", customers);

// 2. Products
const products = Array.from({ length: PRODUCT_COUNT }).map(() => {
    const name = faker.commerce.productName();
    const price = faker.commerce.price({ min: 1000, max: 200000, dec: 0 });

    const catCount = faker.number.int({ min: 1, max: 4 }); // more categories per product
    const assignedCats = faker.helpers
        .arrayElements(categories, catCount)
        .join("|");
    const quantity = faker.number.int({ min: 10, max: 100 });

    return `${name},${price},${assignedCats},${quantity}`;
});

writeCsv("raw_products.csv", "name,price,categories,quantity", products);

// 3. Orders + Order Items
const orders: string[] = [];
const orderItems: string[] = [];

for (let i = 1; i <= ORDER_COUNT; i++) {
    const randomCustomer = faker.helpers.arrayElement(customers);
    const email = randomCustomer.split(",")[1];

    const orderDate = faker.date.past({ years: 1 }).toISOString();
    const status = pickWeightedStatus();

    orders.push(`${email},${orderDate},${status},${i}`);

    const itemCount = faker.number.int({ min: 1, max: 6 }); // allow more items
    const selectedProducts = faker.helpers.arrayElements(products, itemCount);

    selectedProducts.forEach((prod) => {
        const productName = prod.split(",")[0];
        const quantity = faker.number.int({ min: 1, max: 8 });

        orderItems.push(`${i},${productName},${quantity}`);
    });
}

writeCsv(
    "raw_orders.csv",
    "customer_email,order_date,status,order_ref",
    orders,
);
writeCsv("raw_order_items.csv", "order_ref,product_name,quantity", orderItems);

console.log("✅ CSV files generated successfully");
