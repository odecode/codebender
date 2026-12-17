package io.odecode.mobile;

import java.util.regex.Matcher;
import java.util.regex.Pattern;

// Adapted for plain Java from odecode/briev-grammar e56be09 (Apache 2.0,
// res/raw/briev_license.txt). Match whole comments and strings first so
// their contents never get interpreted as code.
final class Briev {
    static final int COMMENT=0xff98aba7, STRING=0xffb5e89b, KEYWORD=0xffd5afff,
        TYPE=0xff78d9e8, VALUE=0xffffc481, CALL=0xff98c3ff, SYMBOL=0xfff89fa9;
    private static final Pattern TOKENS=Pattern.compile(
        "(//[^\\n]*|#\\[(?s:.*?)(?:\\]#|\\z))"
        +"|((?:#b)?\"(?:\\\\.|[^\"\\\\])*+\"?|'(?:\\\\.|[^'\\\\])')"
        +"|(\\$(?:let|const|defn|txn)\\b|\\b(?:state|plain)(?=\\s+let\\b)|\\b(?:"
        +"let|const|init|type|trait|proto|struct|seq|union|enum|impl|obj|cell|extern|coll|"
        +"defn|txn|node|asm|render|frgn|optional|export|import|from|as|op|term|endprogram|"
        +"beginprogram|defer|rollback|mutex|match|hold|test|expect|when|foreach|spawn|await|"
        +"free|keep|trg|within|async|sync|vol|out|spec|pack|atomic|trap|borrow|consume|owned|"
        +"shared|borrowed|box|spill|quote|mem|reg|bootstrap|acquire|bartered|break|halt|pin|"
        +"program|relaxed|release)\\b)"
        +"|(\\b\\w+[#\\$]|\\b[a-z_]\\w*(?=\\s*\\())"
        +"|(#(?:Float|Int|UInt|String|Bool|Char|Blob|Bit|Data|Bits|Lh|Rh|T|Self|Link|System)\\b"
        +"|\\b[A-Z][A-Z0-9_]*[a-z]\\w*\\b)"
        +"|(\\b(?:true|false|[A-Z][A-Z0-9_]*|0x[\\da-fA-F]+|\\d+(?:\\.\\d+)?(?:[eE][+-]?\\d+)?)\\b)"
        +"|([\\[\\]@?!<>=~+*&|^-]+|/)");
    private static final int[] COLORS={COMMENT,STRING,KEYWORD,CALL,TYPE,VALUE,SYMBOL};

    interface Paint { void span(int start,int end,int color); }

    static void highlight(String source,Paint paint) {
        Matcher m=TOKENS.matcher(source);
        while(m.find()) {
            for(int i=0;i<COLORS.length;i++) {
                if(m.start(i+1)<0) continue;
                paint.span(m.start(),m.end(),COLORS[i]);
                break;
            }
        }
    }
}
