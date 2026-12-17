package io.odecode.mobile;

import java.util.ArrayList;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

// Parse completed messages only. A null language denotes ordinary prose.
final class ChatBlock {
    private static final Pattern OPEN=Pattern.compile(
        "(?m)^ {0,3}```([^`\\r\\n]*)\\r?\\n|^[^\\r\\n]+\\.bv:L\\d+(?:-L\\d+)?\\r?\\n\\r?\\n(?=    )");
    private static final Pattern CLOSE=Pattern.compile("(?m)^ {0,3}```[ \\t]*\\r?$");
    private static final Pattern BRIEV=Pattern.compile("(?m)^[ \t]*(?:defn|node|txn)\\s+\\w+\\s*\\(|^[ \t]*term\\s+[^\\n]*;");
    final String text,language;

    private ChatBlock(String text,String language) {
        this.text=text;
        this.language=language;
    }

    boolean isBriev() {
        return "briev".equalsIgnoreCase(language) || "bv".equalsIgnoreCase(language)
            || ("".equals(language) && BRIEV.matcher(text).find());
    }

    static List<ChatBlock> parse(String text) {
        List<ChatBlock> parts=new ArrayList<>();
        Matcher open=OPEN.matcher(text), close=CLOSE.matcher(text);
        int last=0;
        while(open.find(last)) {
            int start=open.end(),end;
            String language=open.group(1),source;
            if(language!=null) {
                if(!close.find(start)) break;
                language=language.trim().split("\\s+",2)[0];
                start=open.start();
                source=text.substring(open.end(),close.start()).replaceFirst("\\r?\\n\\z","");
                end=close.end();
            } else {
                // LineSelection.context keeps the path above four-space-indented source.
                language="briev";
                end=start;
                while(text.startsWith("    ",end)) {
                    int newline=text.indexOf('\n',end);
                    end=newline<0?text.length():newline+1;
                }
                source=text.substring(start,end).replaceFirst("\\r?\\n\\z","").replaceAll("(?m)^    ","");
            }
            if(start>last) parts.add(new ChatBlock(text.substring(last,start),null));
            parts.add(new ChatBlock(source,language));
            last=end;
        }
        if(last<text.length() || parts.isEmpty()) parts.add(new ChatBlock(text.substring(last),null));
        return parts;
    }
}
