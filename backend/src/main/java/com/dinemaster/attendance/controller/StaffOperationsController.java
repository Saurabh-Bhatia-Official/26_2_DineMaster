package com.dinemaster.attendance.controller;

import com.dinemaster.attendance.dto.CheckInRequest;
import com.dinemaster.attendance.dto.ShiftRequest;
import com.dinemaster.security.BranchScopeService;
import com.dinemaster.user.entity.User;
import com.dinemaster.user.repository.UserBranchRepository;
import com.dinemaster.user.repository.UserRepository;
import jakarta.validation.Valid;
import java.time.Duration;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Map;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;
import org.springframework.transaction.annotation.Transactional;

@RestController
@RequestMapping("/api/v1")
public class StaffOperationsController {
    private final JdbcTemplate jdbc;
    private final BranchScopeService branchScope;
    private final UserRepository users;
    private final UserBranchRepository userBranches;

    public StaffOperationsController(JdbcTemplate jdbc, BranchScopeService branchScope,
            UserRepository users, UserBranchRepository userBranches) {
        this.jdbc = jdbc;
        this.branchScope = branchScope;
        this.users = users;
        this.userBranches = userBranches;
    }

    @GetMapping("/branches/{branchId}/shifts")
    @PreAuthorize("hasAuthority('shift:manage')")
    public List<Map<String, Object>> shifts(@PathVariable Long branchId,
            @RequestParam OffsetDateTime from, @RequestParam OffsetDateTime to,
            Authentication authentication) {
        branchScope.requireBranch(authentication, branchId);
        validateRange(from, to);
        return jdbc.queryForList("""
                SELECT s.id, s.tenant_id AS \"tenantId\", s.branch_id AS \"branchId\",
                       s.staff_id AS \"staffId\", u.name AS \"staffName\",
                       s.starts_at AS \"startsAt\", s.ends_at AS \"endsAt\",
                       s.break_minutes AS \"breakMinutes\", s.notes, s.status,
                       s.created_by AS \"createdBy\", s.created_at AS \"createdAt\"
                FROM staff_shifts s JOIN users u ON u.id = s.staff_id
                WHERE s.branch_id = ? AND s.starts_at < ? AND s.ends_at > ?
                ORDER BY s.starts_at, u.name
                """, branchId, to, from);
    }

    @PostMapping("/branches/{branchId}/shifts")
    @PreAuthorize("hasAuthority('shift:manage')")
    @Transactional
    public ResponseEntity<?> createShift(@PathVariable Long branchId,
            @Valid @RequestBody ShiftRequest request, Authentication authentication) {
        User actor = branchScope.requireUser(authentication);
        branchScope.requireBranch(authentication, branchId);
        validateShiftRequest(request);
        requireAssignedStaff(actor, branchId, request.staffId());
        ensureNoOverlap(branchId, request.staffId(), request.startsAt(), request.endsAt(), null);
        Long id = jdbc.queryForObject("""
                INSERT INTO staff_shifts(tenant_id, branch_id, staff_id, starts_at, ends_at,
                    break_minutes, notes, created_by)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?) RETURNING id
                """, Long.class, actor.getTenantId(), branchId, request.staffId(),
                request.startsAt(), request.endsAt(), valueOrZero(request.breakMinutes()),
                blankToNull(request.notes()), actor.getId());
        return ResponseEntity.status(HttpStatus.CREATED).body(shiftById(id));
    }

    @PutMapping("/shifts/{shiftId}")
    @PreAuthorize("hasAuthority('shift:manage')")
    @Transactional
    public ResponseEntity<?> updateShift(@PathVariable Long shiftId,
            @Valid @RequestBody ShiftRequest request, Authentication authentication) {
        User actor = branchScope.requireUser(authentication);
        Long branchId = shiftBranch(shiftId);
        if (branchId == null) return ResponseEntity.notFound().build();
        branchScope.requireBranch(authentication, branchId);
        validateShiftRequest(request);
        requireAssignedStaff(actor, branchId, request.staffId());
        Integer attendanceCount = jdbc.queryForObject(
                "SELECT count(*) FROM staff_attendance WHERE shift_id = ?", Integer.class, shiftId);
        if (attendanceCount != null && attendanceCount > 0) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "A shift with attendance cannot be changed");
        }
        ensureNoOverlap(branchId, request.staffId(), request.startsAt(), request.endsAt(), shiftId);
        int updated = jdbc.update("""
                UPDATE staff_shifts SET staff_id = ?, starts_at = ?, ends_at = ?, break_minutes = ?,
                    notes = ?, updated_at = CURRENT_TIMESTAMP
                WHERE id = ? AND branch_id = ? AND status = 'SCHEDULED'
                """, request.staffId(), request.startsAt(), request.endsAt(),
                valueOrZero(request.breakMinutes()), blankToNull(request.notes()), shiftId, branchId);
        if (updated == 0) return ResponseEntity.notFound().build();
        return ResponseEntity.ok(shiftById(shiftId));
    }

    @DeleteMapping("/shifts/{shiftId}")
    @PreAuthorize("hasAuthority('shift:manage')")
    @Transactional
    public ResponseEntity<?> cancelShift(@PathVariable Long shiftId, Authentication authentication) {
        Long branchId = shiftBranch(shiftId);
        if (branchId == null) return ResponseEntity.notFound().build();
        branchScope.requireBranch(authentication, branchId);
        Integer attendanceCount = jdbc.queryForObject(
                "SELECT count(*) FROM staff_attendance WHERE shift_id = ?", Integer.class, shiftId);
        if (attendanceCount != null && attendanceCount > 0) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "A shift with attendance cannot be cancelled");
        }
        int updated = jdbc.update("UPDATE staff_shifts SET status = 'CANCELLED', updated_at = CURRENT_TIMESTAMP "
                + "WHERE id = ? AND branch_id = ? AND status = 'SCHEDULED'", shiftId, branchId);
        if (updated == 0) return ResponseEntity.notFound().build();
        return ResponseEntity.noContent().build();
    }

    @PostMapping("/branches/{branchId}/attendance/check-in")
    @PreAuthorize("hasAuthority('shift:open')")
    @Transactional
    public ResponseEntity<?> checkIn(@PathVariable Long branchId,
            @RequestBody(required = false) CheckInRequest request, Authentication authentication) {
        User actor = branchScope.requireUser(authentication);
        branchScope.requireBranch(authentication, branchId);
        if (!com.dinemaster.role.Roles.matches(actor.getRole(), "OWNER")
                && !userBranches.isAssigned(actor.getId(), branchId)) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Staff member is not assigned to this branch");
        }
        Long shiftId = request == null ? null : request.shiftId();
        if (shiftId != null) {
            Integer valid = jdbc.queryForObject("""
                    SELECT count(*) FROM staff_shifts
                    WHERE id = ? AND branch_id = ? AND staff_id = ? AND status = 'SCHEDULED'
                      AND starts_at <= CURRENT_TIMESTAMP AND ends_at > CURRENT_TIMESTAMP
                    """, Integer.class, shiftId, branchId, actor.getId());
            if (valid == null || valid == 0) {
                throw new ResponseStatusException(HttpStatus.CONFLICT,
                        "Selected shift is not active or is not assigned to you");
            }
        }
        try {
            Long id = jdbc.queryForObject("""
                    INSERT INTO staff_attendance(tenant_id, branch_id, staff_id, shift_id)
                    VALUES (?, ?, ?, ?) RETURNING id
                    """, Long.class, actor.getTenantId(), branchId, actor.getId(), shiftId);
            return ResponseEntity.status(HttpStatus.CREATED).body(attendanceById(id));
        } catch (org.springframework.dao.DuplicateKeyException ex) {
            throw new ResponseStatusException(HttpStatus.CONFLICT,
                    "You already have an open attendance record or this shift was already attended");
        }
    }

    @GetMapping("/branches/{branchId}/attendance/me")
    @PreAuthorize("hasAuthority('shift:open')")
    public Map<String, Object> myAttendance(@PathVariable Long branchId, Authentication authentication) {
        User actor = branchScope.requireUser(authentication);
        branchScope.requireBranch(authentication, branchId);
        if (!com.dinemaster.role.Roles.matches(actor.getRole(), "OWNER")
                && !userBranches.isAssigned(actor.getId(), branchId)) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Staff member is not assigned to this branch");
        }
        List<Map<String, Object>> open = jdbc.queryForList("""
                SELECT a.id, a.shift_id AS \"shiftId\", a.checked_in_at AS \"checkedInAt\"
                FROM staff_attendance a WHERE a.branch_id = ? AND a.staff_id = ? AND a.checked_out_at IS NULL
                ORDER BY a.checked_in_at DESC LIMIT 1
                """, branchId, actor.getId());
        List<Map<String, Object>> shifts = jdbc.queryForList("""
                SELECT id AS \"shiftId\", starts_at AS \"startsAt\", ends_at AS \"endsAt\",
                       break_minutes AS \"breakMinutes\"
                FROM staff_shifts WHERE branch_id = ? AND staff_id = ? AND status = 'SCHEDULED'
                  AND ends_at > CURRENT_TIMESTAMP
                  AND starts_at < CURRENT_TIMESTAMP + INTERVAL '24 hours'
                ORDER BY starts_at
                """, branchId, actor.getId());
        return Map.of("openAttendance", open.isEmpty() ? Map.of() : open.getFirst(), "shifts", shifts);
    }

    @PostMapping("/branches/{branchId}/attendance/check-out")
    @PreAuthorize("hasAuthority('shift:close')")
    @Transactional
    public ResponseEntity<?> checkOut(@PathVariable Long branchId, Authentication authentication) {
        User actor = branchScope.requireUser(authentication);
        branchScope.requireBranch(authentication, branchId);
        List<Map<String, Object>> open = jdbc.queryForList("""
                SELECT a.id, s.ends_at AS \"scheduledEnd\"
                FROM staff_attendance a LEFT JOIN staff_shifts s ON s.id = a.shift_id
                WHERE a.branch_id = ? AND a.staff_id = ? AND a.checked_out_at IS NULL
                FOR UPDATE OF a
                """, branchId, actor.getId());
        if (open.isEmpty()) throw new ResponseStatusException(HttpStatus.CONFLICT, "No open check-in was found");
        Long id = ((Number) open.getFirst().get("id")).longValue();
        Object scheduledValue = open.getFirst().get("scheduledEnd");
        OffsetDateTime end = scheduledValue instanceof OffsetDateTime value ? value : null;
        OffsetDateTime now = OffsetDateTime.now(java.time.ZoneOffset.UTC);
        int overtime = end == null ? 0 : (int) Math.max(0, Duration.between(end, now).toMinutes());
        jdbc.update("UPDATE staff_attendance SET checked_out_at = ?, overtime_minutes = ? "
                + "WHERE id = ? AND checked_out_at IS NULL", now, overtime, id);
        return ResponseEntity.ok(attendanceById(id));
    }

    @GetMapping("/branches/{branchId}/attendance")
    @PreAuthorize("hasAuthority('attendance:view')")
    public List<Map<String, Object>> attendance(@PathVariable Long branchId,
            @RequestParam OffsetDateTime from, @RequestParam OffsetDateTime to,
            Authentication authentication) {
        branchScope.requireBranch(authentication, branchId);
        validateRange(from, to);
        return jdbc.queryForList("""
                SELECT a.id, a.staff_id AS \"staffId\", u.name AS \"staffName\",
                       a.shift_id AS \"shiftId\", s.starts_at AS \"scheduledStart\",
                       s.ends_at AS \"scheduledEnd\", s.break_minutes AS \"breakMinutes\",
                       a.checked_in_at AS \"checkedInAt\", a.checked_out_at AS \"checkedOutAt\",
                       a.overtime_minutes AS \"overtimeMinutes\"
                FROM staff_attendance a JOIN users u ON u.id = a.staff_id
                LEFT JOIN staff_shifts s ON s.id = a.shift_id
                WHERE a.branch_id = ? AND a.checked_in_at >= ? AND a.checked_in_at < ?
                ORDER BY a.checked_in_at DESC, u.name
                """, branchId, from, to);
    }

    private void requireAssignedStaff(User actor, Long branchId, Long staffId) {
        User staff = users.findById(staffId).orElse(null);
        if (staff == null || !staff.isActive() || !java.util.Objects.equals(staff.getTenantId(), actor.getTenantId())
                || !userBranches.isAssigned(staffId, branchId)) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Active staff member is not assigned to this branch");
        }
    }

    private void validateShiftRequest(ShiftRequest request) {
        if (!request.endsAt().isAfter(request.startsAt())) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Shift end must be after shift start");
        }
        if (Duration.between(request.startsAt(), request.endsAt()).toMinutes() > 24 * 60) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Shift cannot exceed 24 hours");
        }
    }

    private void ensureNoOverlap(Long branchId, Long staffId, OffsetDateTime start,
            OffsetDateTime end, Long excludeId) {
        Integer overlaps = jdbc.queryForObject("""
                SELECT count(*) FROM staff_shifts
                WHERE branch_id = ? AND staff_id = ? AND status = 'SCHEDULED'
                  AND starts_at < ? AND ends_at > ? AND (? = 0 OR id <> ?)
                """, Integer.class, branchId, staffId, end, start,
                excludeId == null ? 0L : excludeId, excludeId == null ? 0L : excludeId);
        if (overlaps != null && overlaps > 0) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Staff member already has an overlapping shift");
        }
    }

    private Map<String, Object> shiftById(Long id) {
        return jdbc.queryForMap("""
                SELECT s.id, s.tenant_id AS \"tenantId\", s.branch_id AS \"branchId\",
                       s.staff_id AS \"staffId\", u.name AS \"staffName\",
                       s.starts_at AS \"startsAt\", s.ends_at AS \"endsAt\",
                       s.break_minutes AS \"breakMinutes\", s.notes, s.status,
                       s.created_by AS \"createdBy\", s.created_at AS \"createdAt\"
                FROM staff_shifts s JOIN users u ON u.id = s.staff_id WHERE s.id = ?
                """, id);
    }

    private Map<String, Object> attendanceById(Long id) {
        return jdbc.queryForMap("""
                SELECT a.id, a.tenant_id AS \"tenantId\", a.branch_id AS \"branchId\",
                       a.staff_id AS \"staffId\", u.name AS \"staffName\",
                       a.shift_id AS \"shiftId\", s.ends_at AS \"scheduledEnd\",
                       a.checked_in_at AS \"checkedInAt\", a.checked_out_at AS \"checkedOutAt\",
                       a.overtime_minutes AS \"overtimeMinutes\"
                FROM staff_attendance a JOIN users u ON u.id = a.staff_id
                LEFT JOIN staff_shifts s ON s.id = a.shift_id WHERE a.id = ?
                """, id);
    }

    private Long shiftBranch(Long shiftId) {
        return jdbc.query("SELECT branch_id FROM staff_shifts WHERE id = ?", rs ->
                rs.next() ? rs.getLong(1) : null, shiftId);
    }

    private void validateRange(OffsetDateTime from, OffsetDateTime to) {
        if (from == null || to == null || !to.isAfter(from)
                || Duration.between(from, to).toDays() > 93) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,
                    "Provide a valid date range no longer than 93 days");
        }
    }

    private int valueOrZero(Integer value) { return value == null ? 0 : value; }
    private String blankToNull(String value) { return value == null || value.isBlank() ? null : value.trim(); }
}
