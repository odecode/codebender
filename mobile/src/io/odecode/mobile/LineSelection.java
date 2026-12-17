package io.odecode.mobile;

import java.util.BitSet;

// Indices refer to the open snapshot, not the visible (recycled) rows.
final class LineSelection {
    static final int LIMIT=16000;
    private final BitSet selected=new BitSet();
    private int anchor=-1;

    boolean contains(int row) { return selected.get(row); }
    int count() { return selected.cardinality(); }
    void clear() { selected.clear(); anchor=-1; }
    void toggle(int row) {
        selected.flip(row);
        anchor=contains(row)?row:-1;
    }
    void extend(int row) {
        if(anchor<0) anchor=row;
        selected.set(Math.min(anchor,row),Math.max(anchor,row)+1);
        anchor=-1;
    }

    String context(String path,String[] lines) {
        StringBuilder out=new StringBuilder();
        for(int start=selected.nextSetBit(0);start>=0;) {
            int end=selected.nextClearBit(start);
            if(out.length()>0) out.append("\n\n");
            out.append(path).append(":L").append(start+1);
            if(end>start+1) out.append("-L").append(end);
            // Indented code blocks also work when the source contains backticks.
            out.append('\n');
            for(int i=start;i<end;i++) out.append("\n    ").append(lines[i]);
            start=selected.nextSetBit(end);
        }
        return out.toString();
    }

    static String message(String prompt,String context) {
        String question=prompt.trim();
        if(question.isEmpty()) throw new IllegalArgumentException("Enter a prompt");
        if(context.isEmpty()) throw new IllegalArgumentException("Select at least one line");
        String text=question+"\n\n"+context;
        if(text.length()>LIMIT) throw new IllegalArgumentException("Over 16,000 characters. Shorten the prompt or select fewer lines.");
        return text;
    }
}
