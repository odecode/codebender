package io.odecode.mobile;

// One consecutive run in the transcript, independent of poll boundaries.
class ToolRun {
    int calls, failures;
    boolean expanded;

    static boolean endsRun(String kind) {
        return kind.equals("assistant_delta") || kind.equals("user") ||
            kind.equals("error") || kind.equals("turn_end");
    }

    String summary() {
        return calls+(calls==1?" tool call":" tool calls")+
            (failures==0?"":" · "+failures+" failed");
    }
}
