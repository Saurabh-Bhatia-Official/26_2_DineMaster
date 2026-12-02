package com.dinemaster.user.controller;

import com.dinemaster.role.Roles;
import com.dinemaster.security.BranchScopeService;
import com.dinemaster.user.entity.User;
import com.dinemaster.user.repository.UserRepository;
import java.util.List;
import java.util.Map;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api/v1/branches/{branchId}/staff")
public class BranchStaffController {
    private final UserRepository users;
    private final BranchScopeService branchScope;

    public BranchStaffController(UserRepository users, BranchScopeService branchScope) {
        this.users = users;
        this.branchScope = branchScope;
    }

    @GetMapping
    @PreAuthorize("isAuthenticated()")
    public List<Map<String, Object>> listAssignedStaff(@PathVariable Long branchId,
            @RequestParam String role, Authentication authentication) {
        String normalizedRole = Roles.canonical(role);
        if (!normalizedRole.equals("WAITER") && !normalizedRole.equals("CHEF")) {
            throw new IllegalArgumentException("role must be WAITER or CHEF");
        }

        User actor = branchScope.requireUser(authentication);
        branchScope.requireBranch(authentication, branchId);
        return users.findActiveStaffAssignedToBranch(actor.getTenantId(), branchId, normalizedRole).stream()
                .map(staff -> Map.<String, Object>of(
                        "id", staff.getId(),
                        "name", staff.getName(),
                        "username", staff.getUsername(),
                        "role", Roles.canonical(staff.getRole()),
                        "active", true,
                        "branchId", branchId))
                .toList();
    }
}
