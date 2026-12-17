package io.odecode.mobile;
import org.json.*;
import java.io.IOException;

public class Smoke {
    static Connection client;
    static JSONObject cursor = new JSONObject();
    static JSONObject call(String op, String text) throws Exception {
        return client.post(cursor.put("op",op).put("text",text));
    }
    static JSONArray poll() throws Exception {
        cursor = call("poll","");
        return (JSONArray)cursor.remove("events");
    }
    public static void main(String[] args) throws Exception {
        ToolRun run=new ToolRun();
        run.calls++;
        assert run.summary().equals("1 tool call");
        run.expanded=true;
        run.calls++;
        run.failures++;
        assert run.summary().equals("2 tool calls · 1 failed");
        assert run.expanded && !new ToolRun().expanded;
        assert !ToolRun.endsRun("tool_result") && !ToolRun.endsRun("tool_call");
        for(String boundary:new String[]{"assistant_delta","user","error","turn_end"})
            assert ToolRun.endsRun(boundary);
        String code = args[0];
        for(String invalid : new String[]{code.replaceFirst("/[0-9a-f]{64}/","/"+ "0".repeat(64)+"/"),
                code.replaceFirst("/[^/]+$","/"+"a".repeat(32))}) {
            client = new Connection(invalid);
            try { poll(); throw new AssertionError(); } catch(IOException expected) {}
        }
        client = new Connection(code);
        JSONArray files=client.post(new JSONObject().put("op","briev_files")).getJSONArray("paths");
        assert files.toList().contains("tests/reader.bv");
        JSONObject req=new JSONObject().put("op","briev_source").put("path","tests/reader.bv");
        String source=client.post(req).getString("source");
        assert source.equals(java.nio.file.Files.readString(java.nio.file.Paths.get("tests/reader.bv")));
        try {
            client.post(req.put("path","../src/codebender.bv"));
            throw new AssertionError("Reader escaped project");
        } catch(Connection.Rejected expected) {}
        String sample=source+"#[ defn\nterm ]# #b\"// \\\"\" 0xFF Print# 'x' // end";
        int[] colors=new int[sample.length()];
        Briev.highlight(sample,(start,end,color)->java.util.Arrays.fill(colors,start,end,color));
        assert colors[0]==Briev.COMMENT;
        assert colors[sample.indexOf("defn")]==Briev.KEYWORD;
        assert colors[sample.indexOf("identity")]==Briev.CALL;
        assert colors[sample.indexOf("Int")]==Briev.TYPE;
        assert colors[sample.indexOf("[true")]==Briev.SYMBOL;
        assert colors[sample.indexOf("true")]==Briev.VALUE;
        assert colors[sample.lastIndexOf("term")]==Briev.COMMENT;
        assert colors[sample.indexOf("// \\")]==Briev.STRING;
        assert colors[sample.indexOf("0xFF")]==Briev.VALUE;
        assert colors[sample.indexOf("Print#")+5]==Briev.CALL;
        assert colors[sample.indexOf("'x'")]==Briev.STRING;
        assert colors[sample.length()-1]==Briev.COMMENT;
        assert poll().length()==0;
        call("send","hello");
        JSONArray all=new JSONArray();
        do {
            for(Object e : poll()) all.put(e);
        } while(cursor.getBoolean("busy"));
        assert all.length()==5 && all.getJSONObject(2).getBoolean("ok");
        EventLog log=new EventLog();
        for(Object event:all) log.add((JSONObject)event);
        assert log.entries.size()==5 && log.entries.get(1).detail().contains("AGENTS.md");
        assert log.entries.get(2).title.equals("Tool result · read");
        assert log.entries.get(2).detail().contains("\n# Loop fixture rules\n");
        log.clear();
        log.add(new JSONObject().put("type","assistant_delta").put("text","Hello"));
        log.add(new JSONObject().put("type","assistant_delta").put("text"," world"));
        assert log.entries.size()==1 && log.entries.get(0).detail().equals("Hello world");
        // The active model rides every poll response.
        assert cursor.getString("model").equals("chatgpt/alpha");
        cursor = new JSONObject();
        assert poll().length()==5;
        JSONObject saved=call("sessions","").getJSONArray("sessions").getJSONObject(0);
        assert saved.getString("title").equals("Fix the picker");
        String old=cursor.getString("chat");
        cursor.put("session","../outside");
        try { call("resume",""); throw new AssertionError(); } catch(Connection.Rejected expected) {}
        cursor.put("session",saved.getString("id"));
        call("resume","");
        JSONArray restored=poll();
        assert !cursor.getString("chat").equals(old) && restored.length()==3;
        assert restored.getJSONObject(0).getString("text").equals("Fix the picker");
        assert restored.getJSONObject(1).getString("text").equals("Done");
        LineSelection lines=new LineSelection();
        lines.toggle(3);
        lines.extend(2);
        lines.toggle(0);
        lines.toggle(1);
        lines.toggle(1);
        assert lines.count()==3 && !lines.contains(1);
        String context=lines.context("tests/reader.bv",source.split("\n",-1));
        assert context.equals("tests/reader.bv:L1\n\n    // Reader fixture\n\ntests/reader.bv:L3-L4\n\n        term value;\n    };");
        java.util.List<ChatBlock> parts=ChatBlock.parse(LineSelection.message("Explain",context));
        assert parts.size()==4 && parts.get(0).text.contains("tests/reader.bv:L1");
        assert parts.get(1).isBriev() && parts.get(1).text.equals("// Reader fixture");
        assert parts.get(3).isBriev() && parts.get(3).text.equals("    term value;\n};");
        String snippet="let x: String = \"``` **literal**\";";
        parts=ChatBlock.parse("**Before**\n```Briev\n"+snippet+"\n```\n`between`\n```java\nterm x;\n```\nAfter");
        assert parts.size()==5 && parts.get(0).text.equals("**Before**\n");
        assert parts.get(1).isBriev() && parts.get(1).text.equals(snippet);
        assert parts.get(2).text.contains("`between`") && !parts.get(3).isBriev();
        assert parts.get(4).text.trim().equals("After");
        assert ChatBlock.parse("```bv\r\nlet x = 1;\r\n```").get(0).isBriev();
        assert ChatBlock.parse("```\n"+source+"```").get(0).isBriev();
        assert ChatBlock.parse("```briev\nunfinished").get(0).language==null;
        lines.clear();
        assert lines.count()==0;
        for(String invalid:new String[]{"  ","x".repeat(16000)}) {
            try { LineSelection.message(invalid,context); throw new AssertionError(); }
            catch(IllegalArgumentException expected) {}
        }
        String resumed=cursor.getString("chat");
        call("send",LineSelection.message("Explain these lines",context));
        boolean seen=false;
        while(!seen) {
            for(Object obj : poll()) if("Thinking…".equals(((JSONObject)obj).optString("text"))) seen=true;
            assert cursor.getBoolean("busy") && resumed.equals(cursor.getString("chat"));
        }
        call("stop","");
        assert poll().getJSONObject(0).getString("reason").equals("stopped");
        call("new","");
        assert poll().length()==0;

        // Model picker: the catalog, the active model, and switching. The
        // companion runs the harness `model`/`models` commands; the fake binary
        // stands in for them.
        ModelMenu menu = new ModelMenu(new String[]{"chatgpt/alpha", "openrouter/openai/alpha:free", "openrouter/vendor/beta"});
        assert menu.rows().equals(java.util.Arrays.asList("OpenAI", "OpenRouter"));
        menu.toggle("OpenRouter");
        assert menu.rows().size()==4;
        menu.filter("ALPHA");
        assert menu.rows().equals(java.util.Arrays.asList("OpenAI", "chatgpt/alpha", "OpenRouter", "openrouter/openai/alpha:free"));
        menu.filter("absent"); assert menu.rows().isEmpty();
        menu.filter(""); assert menu.rows().size()==4;
        JSONObject catalog = client.post(new JSONObject().put("op","models"));
        JSONArray models = catalog.getJSONArray("models");
        assert models.length()==2 && models.getString(0).equals("chatgpt/alpha");
        assert catalog.getString("model").equals("chatgpt/alpha");
        // Selecting a model persists it and reports it; the next poll agrees.
        JSONObject picked = client.post(new JSONObject().put("op","model").put("model","chatgpt/beta"));
        assert picked.getString("model").equals("chatgpt/beta");
        cursor = new JSONObject();  // Reconnect, rather than waiting for the idle long-poll timeout.
        assert poll().length()==0 && cursor.getString("model").equals("chatgpt/beta");
        // An unknown id is refused (409) and does not change the selection.
        try {
            client.post(new JSONObject().put("op","model").put("model","chatgpt/nope"));
            throw new AssertionError();
        } catch(Connection.Rejected expected) {
            assert expected.getMessage().contains("not a selectable");
        }
        assert client.post(new JSONObject().put("op","model")).getString("model").equals("chatgpt/beta");
        System.out.println("PASS: certificate pin, auth, tool events, replay, follow-up, "
            + "live delta, stop, reset, model picker");
    }
}
