package com.dinemaster.security;

import com.dinemaster.user.entity.User;
import java.util.Collection;
import java.util.List;
import org.springframework.security.core.GrantedAuthority;
import org.springframework.security.core.userdetails.UserDetails;

/** User and authorization data loaded once for the lifetime of an HTTP request. */
public final class AuthenticatedUserDetails implements UserDetails {
    private final User user;
    private final String roleCode;
    private final Collection<? extends GrantedAuthority> authorities;
    private volatile List<Long> branchIds = List.of();

    public AuthenticatedUserDetails(User user, String roleCode,
            Collection<? extends GrantedAuthority> authorities) {
        this.user = user;
        this.roleCode = roleCode;
        this.authorities = List.copyOf(authorities);
    }

    public User user() { return user; }
    public String roleCode() { return roleCode; }
    public List<Long> branchIds() { return branchIds; }
    public void setBranchIds(List<Long> branchIds) { this.branchIds = List.copyOf(branchIds); }

    @Override public Collection<? extends GrantedAuthority> getAuthorities() { return authorities; }
    @Override public String getPassword() { return user.getPassword(); }
    @Override public String getUsername() { return user.getUsername(); }
    @Override public boolean isAccountNonExpired() { return true; }
    @Override public boolean isAccountNonLocked() { return true; }
    @Override public boolean isCredentialsNonExpired() { return true; }
    @Override public boolean isEnabled() { return user.isActive(); }
}
