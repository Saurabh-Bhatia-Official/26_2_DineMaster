package com.dinemaster.user.repository;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.core.namedparam.NamedParameterJdbcTemplate;
import org.springframework.stereotype.Repository;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

@Repository
public class UserBranchRepository {
    private final JdbcTemplate jdbc;
    private final NamedParameterJdbcTemplate namedJdbc;
    public UserBranchRepository(JdbcTemplate jdbc, NamedParameterJdbcTemplate namedJdbc) {
        this.jdbc = jdbc;
        this.namedJdbc = namedJdbc;
    }

    public List<Long> findBranchIds(Long userId) {
        return jdbc.query("select branch_id from user_branches where user_id = ? and assignment_verified = true order by branch_id",
                (rs, row) -> rs.getLong(1), userId);
    }

    public Map<Long, List<Long>> findBranchIdsByUserIds(List<Long> userIds) {
        if (userIds == null || userIds.isEmpty()) return Map.of();
        Map<Long, List<Long>> result = new LinkedHashMap<>();
        userIds.forEach(userId -> result.put(userId, new ArrayList<>()));
        namedJdbc.query("select user_id, branch_id from user_branches " +
                        "where user_id in (:userIds) and assignment_verified = true order by user_id, branch_id",
                Map.of("userIds", userIds), (org.springframework.jdbc.core.RowCallbackHandler) rs ->
                        result.get(rs.getLong("user_id")).add(rs.getLong("branch_id")));
        return result;
    }

    public boolean isAssigned(Long userId, Long branchId) {
        Integer count = jdbc.queryForObject(
                "select count(*) from user_branches where user_id = ? and branch_id = ? and assignment_verified = true",
                Integer.class, userId, branchId);
        return count != null && count > 0;
    }

    public void replaceBranches(Long userId, List<Long> branchIds) {
        jdbc.update("delete from user_branches where user_id = ?", userId);
        branchIds.stream().distinct().forEach(branchId ->
                jdbc.update("insert into user_branches (user_id, branch_id, assignment_verified) values (?, ?, true)", userId, branchId));
    }
}
