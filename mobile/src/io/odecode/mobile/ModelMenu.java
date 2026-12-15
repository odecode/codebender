package io.odecode.mobile;

import java.util.*;

/** Rows are provider labels (no slash) or full, selectable model IDs. */
final class ModelMenu {
    private final Map<String, List<String>> groups = new TreeMap<>();
    private final Set<String> expanded = new HashSet<>(), hiddenMatches = new HashSet<>();
    private String query = "";

    ModelMenu(String[] ids) {
        for (String id : ids) {
            int slash = id.indexOf('/');
            if (slash < 1 || slash == id.length()-1) continue;
            String prefix = id.substring(0, slash);
            String group = prefix.equals("chatgpt") ? "OpenAI" : prefix.equals("openrouter") ? "OpenRouter" : prefix;
            groups.computeIfAbsent(group, k -> new ArrayList<>()).add(id);
        }
    }

    void filter(String text) {
        query = text.trim().toLowerCase(Locale.ROOT);
        hiddenMatches.clear();
    }

    void toggle(String group) {
        Set<String> state = query.isEmpty() ? expanded : hiddenMatches;
        if (!state.add(group)) state.remove(group);
    }

    boolean open(String group) {
        return query.isEmpty() ? expanded.contains(group) : !hiddenMatches.contains(group);
    }

    List<String> rows() {
        List<String> rows = new ArrayList<>();
        for (Map.Entry<String,List<String>> group : groups.entrySet()) {
            boolean first = true;
            for (String id : group.getValue()) {
                if (!id.toLowerCase(Locale.ROOT).contains(query)) continue;
                if (first) { rows.add(group.getKey()); first = false; }
                if (open(group.getKey())) rows.add(id);
            }
        }
        return rows;
    }
}
