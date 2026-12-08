INSERT INTO permissions (code, description)
VALUES ('tenant:update', 'Update tenant details'),
       ('audit:view', 'View platform audit events')
ON CONFLICT (code) DO NOTHING;

INSERT INTO role_permissions (role_id, permission_id)
SELECT roles.id, permissions.id
FROM roles CROSS JOIN permissions
WHERE roles.code = 'SUPER_ADMIN'
  AND roles.tenant_id IS NULL
  AND permissions.code IN ('tenant:update', 'audit:view')
ON CONFLICT DO NOTHING;
