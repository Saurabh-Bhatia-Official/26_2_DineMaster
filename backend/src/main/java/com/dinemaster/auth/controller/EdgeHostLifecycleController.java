package com.dinemaster.auth.controller;

import com.dinemaster.auth.dto.EdgeHostRevokeRequest;
import com.dinemaster.security.BranchScopeService;
import com.dinemaster.user.entity.User;
import jakarta.validation.Valid;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.core.Authentication;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.Map;
import java.util.UUID;

/** Development-only Edge host lifecycle operations. */
@RestController
@RequestMapping("/api/v1/auth/edge-hosts")
public class EdgeHostLifecycleController {
    private final JdbcTemplate jdbc;
    private final BranchScopeService branchScope;
    private final boolean enabled;

    public EdgeHostLifecycleController(JdbcTemplate jdbc, BranchScopeService branchScope,
            @Value("${dinemaster.edge-control-plane-enabled:false}") boolean enabled) {
        this.jdbc = jdbc;
        this.branchScope = branchScope;
        this.enabled = enabled;
    }

    @PostMapping("/{hostId}/revoke")
    @PreAuthorize("hasAuthority('edge_host:revoke')")
    @Transactional
    public ResponseEntity<?> revoke(@PathVariable UUID hostId, Authentication authentication,
            @Valid @RequestBody EdgeHostRevokeRequest body) {
        if (!enabled) return ResponseEntity.status(HttpStatus.NOT_FOUND)
                .body(Map.of("code", "EDGE_CONTROL_PLANE_DISABLED"));
        User actor = branchScope.requireUser(authentication);
        var hosts = jdbc.query("select tenant_id,branch_id,state from ops.edge_hosts where id=? for update",
                (rs, n) -> new HostRow(rs.getLong("tenant_id"), rs.getLong("branch_id"), rs.getString("state")), hostId);
        if (hosts.isEmpty()) return ResponseEntity.notFound().build();
        HostRow host = hosts.get(0);
        if (!java.util.Objects.equals(actor.getTenantId(), host.tenantId)) return ResponseEntity.notFound().build();
        branchScope.requireBranch(authentication, host.branchId);
        if (!"ACTIVE".equals(host.state)) return ResponseEntity.status(HttpStatus.CONFLICT)
                .body(Map.of("code", "EDGE_HOST_NOT_ACTIVE"));

        int updated = jdbc.update("update ops.edge_hosts set state='REVOKED',revoked_at=CURRENT_TIMESTAMP,"
                        + "sync_epoch=sync_epoch+1 where id=? and state='ACTIVE'", hostId);
        if (updated != 1) return ResponseEntity.status(HttpStatus.CONFLICT)
                .body(Map.of("code", "EDGE_HOST_STATE_CHANGED"));
        jdbc.update("update ops.edge_host_refresh_families set revoked_at=COALESCE(revoked_at,CURRENT_TIMESTAMP) where host_id=?", hostId);
        jdbc.update("update ops.edge_host_refresh_tokens set revoked_at=COALESCE(revoked_at,CURRENT_TIMESTAMP) where host_id=?", hostId);
        jdbc.update("insert into ops.edge_host_events(host_id,tenant_id,branch_id,actor_user_id,event_type,reason) "
                        + "values (?,?,?,?,'REVOKED',?)",
                hostId, host.tenantId, host.branchId, actor.getId(), body.reason().trim());
        return ResponseEntity.ok(Map.of("hostId", hostId, "state", "REVOKED", "credentialsRevoked", true));
    }

    private record HostRow(long tenantId, long branchId, String state) { }
}
