package io.odecode.mobile;

import java.util.ArrayList;
import java.util.Iterator;
import org.json.*;

// A chronological reading view. Adjacent streamed text is one readable entry.
final class EventLog {
    final ArrayList<Entry> entries=new ArrayList<>();
    final java.util.HashMap<String,String> calls=new java.util.HashMap<>();
    void clear() { entries.clear(); calls.clear(); }
    void add(JSONObject event) {
        String kind=event.optString("type"), id=event.optString("id");
        if(kind.equals("assistant_delta") && !entries.isEmpty()) {
            Entry last=entries.get(entries.size()-1);
            if(last.text!=null) { last.text.append(event.optString("text")); return; }
        }
        String title;
        switch(kind) {
            case "user": title="User message"; break;
            case "assistant_delta": title="Assistant message"; break;
            case "tool_call": title="Tool call · "+event.optString("name"); calls.put(id,event.optString("name")); break;
            case "tool_result":
                String name=calls.remove(id);
                title=(event.has("ok")&&!event.optBoolean("ok")?"Tool failed":"Tool result")+(name==null?"":" · "+name); break;
            case "turn_end": title="Turn ended · "+event.optString("reason"); calls.clear(); break;
            case "error": title="Error"; break;
            default: title=kind;
        }
        entries.add(new Entry(title,event));
    }
    static final class Entry {
        final String title;
        final JSONObject event;
        final StringBuilder text;
        Entry(String title,JSONObject event) {
            this.title=title; this.event=event;
            text=event.optString("type").equals("assistant_delta")?new StringBuilder(event.optString("text")):null;
        }
        String preview() {
            CharSequence value=text!=null?text:event.optString("text",event.optString("output",event.optString("message",event.optString("args",""))));
            return value.subSequence(0,Math.min(120,value.length())).toString().replace('\n',' ');
        }
        String detail() {
            if(text!=null) return text.toString();
            StringBuilder out=new StringBuilder();
            for(Iterator<String> it=event.keys();it.hasNext();) {
                String key=it.next(); if(key.equals("type")) continue;
                Object value=event.opt(key);
                if(out.length()>0) out.append("\n\n");
                out.append(key).append(":\n");
                try {
                    out.append(value instanceof JSONObject?((JSONObject)value).toString(2):value instanceof JSONArray?((JSONArray)value).toString(2):value);
                } catch(JSONException ex) { out.append(value); }
            }
            return out.toString();
        }
    }
}
