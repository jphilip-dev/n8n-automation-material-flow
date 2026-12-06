-- =========================================================
-- MATERIALFLOW
-- Database Schema
-- =========================================================

-- WARNING: This deletes the entire MaterialFlow schema
DROP SCHEMA IF EXISTS n8n_project_material_flow CASCADE;

-- =========================================================
-- SCHEMA AND EXTENSIONS
-- =========================================================

CREATE SCHEMA n8n_project_material_flow;

CREATE SCHEMA IF NOT EXISTS extensions;

CREATE EXTENSION IF NOT EXISTS pgcrypto
WITH SCHEMA extensions;

SET search_path TO n8n_project_material_flow;


-- =========================================================
-- ENUM TYPES
-- =========================================================

CREATE TYPE employee_role AS ENUM (
    'employee',
    'manager'
);

CREATE TYPE department AS ENUM (
    'warehouse',
    'procurement',
    'production'
);

CREATE TYPE transaction_status AS ENUM (
    'pending',
    'approved',
    'rejected'
);


-- =========================================================
-- AUTOMATIC UPDATED_AT TRIGGER FUNCTION
-- =========================================================

CREATE OR REPLACE FUNCTION update_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;


-- =========================================================
-- EMPLOYEES TABLE
-- =========================================================

CREATE TABLE employees (
    id INTEGER GENERATED ALWAYS AS IDENTITY
        (START WITH 1001) PRIMARY KEY,

    full_name TEXT NOT NULL,

    department department NOT NULL,

    role employee_role NOT NULL DEFAULT 'employee',

    email TEXT UNIQUE,

    pin_hash TEXT NOT NULL,

    is_active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TRIGGER employees_updated_at
BEFORE UPDATE ON employees
FOR EACH ROW
EXECUTE FUNCTION update_updated_at();


-- =========================================================
-- TRANSACTIONS TABLE
-- =========================================================

CREATE TABLE transactions (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    transaction_number TEXT UNIQUE NOT NULL,

    transaction_type TEXT NOT NULL
        CHECK (transaction_type IN ('receiving', 'issuance')),

    -- Employee who submitted the transaction
    employee_id INTEGER NOT NULL
        REFERENCES employees(id),

    -- Warehouse for receiving;
    -- requesting department for issuance
    department department NOT NULL,

    -- Receiving details
    supplier TEXT,
    purchase_order TEXT,

    -- Issuance details
    requester TEXT,
    work_order TEXT,

    transaction_date DATE NOT NULL DEFAULT CURRENT_DATE,

    notes TEXT,

    status transaction_status NOT NULL DEFAULT 'pending',

    -- Approval details
    reviewed_by INTEGER REFERENCES employees(id),
    reviewed_at TIMESTAMPTZ,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    -- Business rules
    CONSTRAINT transaction_decision_consistent
    CHECK (
        (
            status = 'pending'
            AND reviewed_by IS NULL
            AND reviewed_at IS NULL
        )
        OR
        (
            status = 'approved'
            AND reviewed_by IS NOT NULL
            AND reviewed_at IS NOT NULL
        )
        OR
        (
            status = 'rejected'
            AND reviewed_by IS NOT NULL
            AND reviewed_at IS NOT NULL
        )
    ),

    CONSTRAINT receiving_department_check
    CHECK (
        transaction_type <> 'receiving'
        OR department = 'warehouse'
    )
);


-- =========================================================
-- TRANSACTION NUMBER GENERATION
-- =========================================================

CREATE SEQUENCE transaction_number_seq START WITH 1;

CREATE OR REPLACE FUNCTION generate_transaction_number()
RETURNS TRIGGER AS $$
BEGIN
    NEW.transaction_number :=
        CASE NEW.transaction_type
            WHEN 'receiving' THEN 'RCV'
            WHEN 'issuance' THEN 'ISS'
        END
        || '-'
        || TO_CHAR(NEW.transaction_date, 'YYYYMMDD')
        || '-'
        || LPAD(
            NEXTVAL(
                'n8n_project_material_flow.transaction_number_seq'
            )::TEXT,
            4,
            '0'
        );

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER set_transaction_number
BEFORE INSERT ON transactions
FOR EACH ROW
EXECUTE FUNCTION generate_transaction_number();

CREATE TRIGGER transactions_updated_at
BEFORE UPDATE ON transactions
FOR EACH ROW
EXECUTE FUNCTION update_updated_at();


-- =========================================================
-- MATERIALS TABLE
-- =========================================================

CREATE SEQUENCE material_code_seq START WITH 1;

CREATE TABLE materials (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    material_code TEXT UNIQUE NOT NULL DEFAULT (
        'MAT-' || LPAD(
            NEXTVAL('material_code_seq')::TEXT,
            5,
            '0'
        )
    ),

    name TEXT NOT NULL,

    description TEXT,

    unit TEXT NOT NULL,

    current_stock NUMERIC(14,2) NOT NULL DEFAULT 0,

    reorder_level NUMERIC(14,2) NOT NULL DEFAULT 0,

    is_active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT materials_name_not_empty
        CHECK (TRIM(name) <> ''),

    CONSTRAINT materials_unit_not_empty
        CHECK (TRIM(unit) <> ''),

    CONSTRAINT materials_stock_nonnegative
        CHECK (current_stock >= 0),

    CONSTRAINT materials_reorder_nonnegative
        CHECK (reorder_level >= 0)
);

-- Prevent duplicate material names regardless of
-- letter casing or surrounding whitespace
CREATE UNIQUE INDEX materials_name_unique
ON materials (LOWER(TRIM(name)));

CREATE TRIGGER materials_updated_at
BEFORE UPDATE ON materials
FOR EACH ROW
EXECUTE FUNCTION update_updated_at();


-- =========================================================
-- TRANSACTION ITEMS TABLE
-- =========================================================

CREATE TABLE transaction_items (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    transaction_id BIGINT NOT NULL
        REFERENCES transactions(id)
        ON DELETE CASCADE,

    material_id BIGINT NOT NULL
        REFERENCES materials(id),

    quantity NUMERIC(14,2) NOT NULL,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT unique_transaction_material
        UNIQUE (transaction_id, material_id),

    CONSTRAINT transaction_item_quantity_positive
        CHECK (quantity > 0)
);


-- =========================================================
-- APPROVAL TOKENS TABLE
-- =========================================================

CREATE TABLE approval_tokens (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    transaction_id BIGINT NOT NULL
        REFERENCES transactions(id)
        ON DELETE CASCADE,

    recipient_user_id BIGINT NOT NULL
        REFERENCES employees(id),

    -- SHA-256 hash of the original random token
    token_hash TEXT NOT NULL UNIQUE,

    -- Action permitted by this token
    action TEXT NOT NULL
        CHECK (action IN ('approve', 'reject')),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    expires_at TIMESTAMPTZ NOT NULL,

    -- NULL means the token has not been used
    used_at TIMESTAMPTZ,

    CONSTRAINT approval_token_expiration
        CHECK (expires_at > created_at)
);


-- =========================================================
-- SAMPLE DATA
-- =========================================================

-- Sample employees
INSERT INTO employees (
    full_name,
    department,
    role,
    email,
    pin_hash
)
VALUES
(
    'John Smith',
    'warehouse',
    'employee',
    'worker@example.com',
    extensions.crypt(
        '123456',
        extensions.gen_salt('bf', 12)
    )
),
(
    'Mary Johnson',
    'warehouse',
    'manager',
    'manager@example.com',
    extensions.crypt(
        '123456',
        extensions.gen_salt('bf', 12)
    )
),
(
    'David Brown',
    'production',
    'employee',
    'david@example.com',
    extensions.crypt(
        '123456',
        extensions.gen_salt('bf', 12)
    )
);


-- Sample materials
INSERT INTO materials (
    name,
    unit,
    current_stock,
    reorder_level
)
VALUES
    ('Steel Tube', 'pcs', 10, 10),
    ('Steel Plate', 'pcs', 10, 10),
    ('Copper Wire', 'rolls', 10, 5),
    ('Aluminum Bar', 'pcs', 10, 10),
    ('Stainless Steel Sheet', 'pcs', 10, 5),
    ('Welding Rod', 'boxes', 10, 5),
    ('Hex Bolt M10', 'pcs', 10, 50),
    ('Industrial Paint', 'gallons', 0, 5);
