package com.dinemaster.tenant;

import com.dinemaster.auth.entity.AuthAuditLog;
import com.dinemaster.auth.repository.AuthAuditLogRepository;
import java.util.Map;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Sort;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api/v1/super-admin/audit-logs")
public class SuperAdminAuditController {
    private final AuthAuditLogRepository auditLogs;

    public SuperAdminAuditController(AuthAuditLogRepository auditLogs) {
        this.auditLogs = auditLogs;
    }

    @GetMapping
    @PreAuthorize("hasRole('SUPER_ADMIN') and hasAuthority('audit:view')")
    public ResponseEntity<?> list(
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "25") int size) {
        if (page < 0) return ResponseEntity.badRequest().body(Map.of("error", "page must be zero or greater"));
        int pageSize = Math.min(Math.max(size, 1), 100);
        Page<AuthAuditLog> result = auditLogs.findAllByOrderByCreatedAtDesc(
                PageRequest.of(page, pageSize, Sort.by(Sort.Direction.DESC, "createdAt")));
        return ResponseEntity.ok(Map.of(
                "items", result.getContent().stream().map(entry -> Map.of(
                        "id", entry.getId(),
                        "userId", entry.getUserId() == null ? "" : entry.getUserId(),
                        "username", entry.getUsername(),
                        "action", entry.getAction(),
                        "success", entry.isSuccess(),
                        "createdAt", entry.getCreatedAt(),
                        "actorUserId", entry.getActorUserId() == null ? "" : entry.getActorUserId(),
                        "tenantId", entry.getTenantId() == null ? "" : entry.getTenantId(),
                        "branchId", entry.getBranchId() == null ? "" : entry.getBranchId(),
                        "reason", entry.getReason() == null ? "" : entry.getReason())).toList(),
                "page", result.getNumber(),
                "size", result.getSize(),
                "totalItems", result.getTotalElements(),
                "totalPages", result.getTotalPages()));
    }
}
