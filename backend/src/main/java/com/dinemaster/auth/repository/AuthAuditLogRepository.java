package com.dinemaster.auth.repository;

import com.dinemaster.auth.entity.AuthAuditLog;
import org.springframework.data.jpa.repository.JpaRepository;
import java.util.UUID;
import java.util.List;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;

public interface AuthAuditLogRepository extends JpaRepository<AuthAuditLog, UUID> {
    List<AuthAuditLog> findTop100ByUserIdAndTenantIdOrderByCreatedAtDesc(Long userId, Long tenantId);
    Page<AuthAuditLog> findAllByOrderByCreatedAtDesc(Pageable pageable);
}
