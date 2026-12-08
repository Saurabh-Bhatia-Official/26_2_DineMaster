package com.dinemaster.tenant;

import com.dinemaster.auth.service.AuthAuditService;
import com.dinemaster.tenant.dto.TenantCreateRequest;
import com.dinemaster.tenant.dto.TenantUpdateRequest;
import com.dinemaster.user.entity.User;
import com.dinemaster.user.repository.UserBranchRepository;
import com.dinemaster.user.repository.UserRepository;
import com.dinemaster.user.repository.UserRoleRepository;
import com.dinemaster.auth.repository.RefreshTokenRepository;
import com.dinemaster.auth.repository.AuthDeviceRepository;
import java.time.OffsetDateTime;
import jakarta.validation.Valid;
import java.util.Map;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.security.core.Authentication;
import org.springframework.jdbc.core.JdbcTemplate;

@RestController
@RequestMapping({"/api/v1/super-admin/tenants", "/api/v1/tenants"})
public class TenantController {
    private final TenantRepository tenants;
    private final UserRepository users;
    private final UserBranchRepository userBranches;
    private final UserRoleRepository userRoles;
    private final PasswordEncoder passwordEncoder;
    private final AuthAuditService audit;
    private final RefreshTokenRepository refreshTokens;
    private final AuthDeviceRepository devices;
    private final JdbcTemplate jdbc;

    public TenantController(TenantRepository tenants, UserRepository users,
            UserBranchRepository userBranches, UserRoleRepository userRoles,
            PasswordEncoder passwordEncoder, AuthAuditService audit,
            RefreshTokenRepository refreshTokens, AuthDeviceRepository devices, JdbcTemplate jdbc) {
        this.tenants = tenants;
        this.users = users;
        this.userBranches = userBranches;
        this.userRoles = userRoles;
        this.passwordEncoder = passwordEncoder;
        this.audit = audit;
        this.refreshTokens = refreshTokens;
        this.devices = devices;
        this.jdbc = jdbc;
    }

    @GetMapping
    @PreAuthorize("hasRole('SUPER_ADMIN') and hasAuthority('tenant:view')")
    public java.util.List<Tenant> list() {
        return tenants.findAll();
    }

    @GetMapping("/{tenantId}")
    @PreAuthorize("hasRole('SUPER_ADMIN') and hasAuthority('tenant:view')")
    public ResponseEntity<?> detail(@PathVariable Long tenantId) {
        Tenant tenant = tenants.findById(tenantId).orElse(null);
        if (tenant == null) return ResponseEntity.notFound().build();
        return ResponseEntity.ok(Map.of(
                "tenant", tenant,
                "userCount", users.countByTenantId(tenantId),
                "activeUserCount", users.countActiveByTenantId(tenantId),
                "branchCount", jdbc.queryForObject(
                        "select count(*) from restaurants where tenant_id = ? and deleted_at is null",
                        Long.class, tenantId)));
    }

    @PutMapping("/{tenantId}")
    @Transactional
    @PreAuthorize("hasRole('SUPER_ADMIN') and hasAuthority('tenant:update')")
    public ResponseEntity<?> update(@PathVariable Long tenantId,
            @Valid @RequestBody TenantUpdateRequest request, Authentication authentication) {
        Tenant tenant = tenants.findById(tenantId).orElse(null);
        if (tenant == null) return ResponseEntity.notFound().build();
        tenant.setName(request.name().trim());
        Tenant saved = tenants.save(tenant);
        audit.record(null, authentication.getName(), "TENANT_UPDATED", true);
        return ResponseEntity.ok(saved);
    }

    @PostMapping
    @Transactional
    @PreAuthorize("hasRole('SUPER_ADMIN') and hasAuthority('tenant:create')")
    public ResponseEntity<?> create(@Valid @RequestBody TenantCreateRequest request, Authentication authentication) {
        String username = request.ownerUsername().trim();
        if (users.existsByUsername(username)) {
            return ResponseEntity.status(HttpStatus.CONFLICT).body(Map.of("error", "Username already exists"));
        }

        Tenant tenant = tenants.save(new Tenant(request.name().trim()));
        jdbc.update("""
                INSERT INTO tax_slabs(tenant_id, name, rate_percent)
                VALUES (?, 'GST 0%', 0), (?, 'GST 5%', 5), (?, 'GST 12%', 12), (?, 'GST 18%', 18)
                """, tenant.getId(), tenant.getId(), tenant.getId(), tenant.getId());
        User owner = new User();
        owner.setName(request.ownerName().trim());
        owner.setUsername(username);
        owner.setPassword(passwordEncoder.encode(request.ownerPassword()));
        owner.setRole("OWNER");
        owner.setTenantId(tenant.getId());
        owner.setActive(true);
        User savedOwner = users.save(owner);
        userRoles.replaceRole(savedOwner.getId(), tenant.getId(), "OWNER");
        userBranches.replaceBranches(savedOwner.getId(), java.util.List.of());
        audit.record(null, authentication.getName(), "TENANT_CREATED", true);
        return ResponseEntity.status(HttpStatus.CREATED).body(Map.of(
                "tenant", tenant,
                "owner", Map.of("id", savedOwner.getId(), "username", savedOwner.getUsername(), "role", "OWNER")));
    }

    @PatchMapping("/{tenantId}/suspend")
    @Transactional
    @PreAuthorize("hasRole('SUPER_ADMIN') and hasAuthority('tenant:suspend')")
    public ResponseEntity<?> suspend(@PathVariable Long tenantId, Authentication authentication) {
        Tenant tenant = tenants.findById(tenantId).orElse(null);
        if (tenant == null) return ResponseEntity.notFound().build();
        tenant.setActive(false);
        tenants.save(tenant);
        for (User user : users.findAllByTenantId(tenantId)) {
            user.setPermissionVersion(user.getPermissionVersion() + 1);
            users.save(user);
            refreshTokens.findAllByUserIdAndRevokedAtIsNull(user.getId()).forEach(token -> {
                token.setRevokedAt(OffsetDateTime.now());
                refreshTokens.save(token);
            });
            devices.findAllByUserIdAndActiveTrue(user.getId()).forEach(device -> {
                device.setActive(false);
                devices.save(device);
            });
        }
        audit.record(null, authentication.getName(), "TENANT_SUSPENDED", true);
        return ResponseEntity.noContent().build();
    }

    @PatchMapping("/{tenantId}/activate")
    @Transactional
    @PreAuthorize("hasRole('SUPER_ADMIN') and hasAuthority('tenant:activate')")
    public ResponseEntity<?> activate(@PathVariable Long tenantId, Authentication authentication) {
        Tenant tenant = tenants.findById(tenantId).orElse(null);
        if (tenant == null) return ResponseEntity.notFound().build();
        tenant.setActive(true);
        tenants.save(tenant);
        audit.record(null, authentication.getName(), "TENANT_ACTIVATED", true);
        return ResponseEntity.noContent().build();
    }
}
