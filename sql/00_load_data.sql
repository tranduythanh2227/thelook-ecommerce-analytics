-- DDL for core tables in the thelook schema (users, products, orders, order_items).
-- Data is loaded read-only from CSV files in data/raw/.

CREATE SCHEMA IF NOT EXISTS thelook;

DROP TABLE IF EXISTS thelook.users CASCADE;
CREATE TABLE thelook.users (
    id              INT PRIMARY KEY,
    first_name      VARCHAR(100),
    last_name       VARCHAR(100),
    email           VARCHAR(255),
    age             INT,
    gender          VARCHAR(20),
    state           VARCHAR(150),
    street_address  TEXT,
    postal_code     VARCHAR(50),
    city            VARCHAR(150),
    country         VARCHAR(100),
    latitude        NUMERIC,
    longitude       NUMERIC,
    traffic_source  VARCHAR(100),
    created_at      TIMESTAMPTZ
);

DROP TABLE IF EXISTS thelook.products CASCADE;
CREATE TABLE thelook.products (
    id                      INT PRIMARY KEY,
    cost                    NUMERIC,
    category                VARCHAR(100),
    name                    TEXT,
    brand                   VARCHAR(150),
    retail_price            NUMERIC,
    department              VARCHAR(50),
    sku                     VARCHAR(100),
    distribution_center_id  INT
);

DROP TABLE IF EXISTS thelook.orders CASCADE;
CREATE TABLE thelook.orders (
    order_id        INT PRIMARY KEY,
    user_id         INT,
    status          VARCHAR(50),
    gender          VARCHAR(20),
    created_at      TIMESTAMPTZ,
    returned_at     TIMESTAMPTZ,
    shipped_at      TIMESTAMPTZ,
    delivered_at    TIMESTAMPTZ,
    num_of_item     INT
);

DROP TABLE IF EXISTS thelook.order_items CASCADE;
CREATE TABLE thelook.order_items (
    id                  INT PRIMARY KEY,
    order_id            INT,
    user_id             INT,
    product_id          INT,
    inventory_item_id   INT,
    status              VARCHAR(50),
    created_at          TIMESTAMPTZ,
    shipped_at          TIMESTAMPTZ,
    delivered_at        TIMESTAMPTZ,
    returned_at         TIMESTAMPTZ,
    sale_price          NUMERIC
);
