CREATE ROLE ord3rly_cashier NOLOGIN;
CREATE ROLE ord3rly_admin NOLOGIN;

CREATE ROLE app_cashier LOGIN PASSWORD 'Cashier123' IN ROLE ord3rly_cashier;
CREATE ROLE app_admin LOGIN PASSWORD 'Admin123' IN ROLE ord3rly_admin;