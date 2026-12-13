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
        String code = args[0];
        for(String invalid : new String[]{code.replaceFirst("/[0-9a-f]{64}/","/"+ "0".repeat(64)+"/"),
                code.replaceFirst("/[^/]+$","/"+"a".repeat(32))}) {
            client = new Connection(invalid);
            try { poll(); throw new AssertionError(); } catch(IOException expected) {}
        }
        client = new Connection(code);
        assert poll().length()==0;
        call("send","hello");
        JSONArray all=new JSONArray();
        do {
            for(Object e : poll()) all.put(e);
        } while(cursor.getBoolean("busy"));
        assert all.length()==5 && all.getJSONObject(2).getBoolean("ok");
        cursor = new JSONObject();
        assert poll().length()==5;
        call("send","follow\nup");
        boolean seen=false;
        while(!seen) {
            for(Object obj : poll()) if("Thinking…".equals(((JSONObject)obj).optString("text"))) seen=true;
            assert cursor.getBoolean("busy");
        }
        call("stop","");
        assert poll().getJSONObject(0).getString("reason").equals("stopped");
        call("new","");
        assert poll().length()==0;
        System.out.println("PASS: certificate pin, auth, tool events, replay, follow-up, live delta, stop, reset");
    }
}
