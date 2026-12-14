CREATE ROLE ord3rly_cashier NOLOGIN;
CREATE ROLE ord3rly_admin NOLOGIN;

CREATE ROLE app_cashier LOGIN PASSWORD 'Cashier123' IN ROLE ord3rly_cashier;
CREATE ROLE app_admin LOGIN PASSWORD 'Admin123' IN ROLE ord3rly_admin;

GRANT ord3rly_admin TO admin_user;
GRANT ord3rly_cashier TO cashier_user;

SELECT r.rolname AS login_user, g.rolname AS member_of
FROM pg_roles r
JOIN pg_auth_members m ON m.member = r.oid
JOIN pg_roles g ON g.oid = m.roleid
WHERE r.rolname IN ('admin_user', 'cashier_user', 'app_admin', 'app_cashier')
ORDER BY 1;