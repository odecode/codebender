package io.odecode.mobile;

import android.app.*;
import android.content.*;
import android.graphics.*;
import android.graphics.drawable.GradientDrawable;
import android.os.*;
import android.text.*;
import android.text.style.*;
import java.util.regex.*;
import android.view.*;
import android.widget.*;
import java.util.*;
import java.util.concurrent.*;
import org.json.*;

public class MainActivity extends Activity {
    static final int BG=0xff111515, PANEL=0xff202626, FG=0xfff2f5f3, MUTED=0xffa4afaf,
        MINT=0xffaef2cb, RED=0xffffa69c, EDGE=0xff343c3c, WRAP=-2, FULL=-1;
    final ExecutorService poller=Executors.newFixedThreadPool(2);
    final ExecutorService actions=Executors.newSingleThreadExecutor();
    final Map<String,Tool> tools=new HashMap<>();
    final List<ToolGroup> groups=new ArrayList<>();
    ToolGroup currentGroup;
    final EventLog log=new EventLog();
    AlertDialog logDialog, detailDialog;
    BaseAdapter logRows;
    boolean collapseTools;
    LinearLayout page, feed;
    ScrollView scroll;
    EditText input;
    TextView send, state, title, plus, answer, working, model;
    View welcome;
    volatile Connection connection;
    volatile boolean active;
    volatile int generation;
    boolean online, busy, pending;
    int pos;
    String chat="", code="", activeModel="";
    SharedPreferences prefs;

    int dp(int n) { return Math.round(n*getResources().getDisplayMetrics().density); }
    void pad(View v,int x,int y) { v.setPadding(dp(x),dp(y),dp(x),dp(y)); }
    LinearLayout box(boolean horizontal) {
        LinearLayout l=new LinearLayout(this);
        l.setOrientation(horizontal?LinearLayout.HORIZONTAL:LinearLayout.VERTICAL);
        l.setGravity(Gravity.CENTER_VERTICAL);
        return l;
    }
    void round(View v,int color,int r) {
        GradientDrawable g=new GradientDrawable();
        g.setColor(color);
        g.setCornerRadius(dp(r));
        v.setBackground(g);
    }
    TextView label(String s,int size,int color) {
        TextView t=new TextView(this);
        t.setText(s); t.setTextSize(size); t.setTextColor(color);
        t.setLineSpacing(dp(2),1);
        return t;
    }
    TextView button(String s,String description,View.OnClickListener action) {
        TextView v=label(s,23,FG);
        v.setContentDescription(description);
        v.setGravity(Gravity.CENTER);
        v.setOnClickListener(action);
        v.setFocusable(true);
        return v;
    }
    ImageView logo(int size) {
        ImageView v=new ImageView(this);
        v.setImageResource(R.drawable.logo);
        v.setLayoutParams(new LinearLayout.LayoutParams(dp(size),dp(size)));
        return v;
    }
    EditText field(String hint) {
        EditText e=new EditText(this);
        e.setHint(hint); e.setHintTextColor(MUTED); e.setTextColor(FG); e.setTextSize(16);
        round(e,PANEL,18); pad(e,16,14);
        return e;
    }
    @Override public void onCreate(Bundle b) {
        super.onCreate(b);
        prefs=getSharedPreferences("private",MODE_PRIVATE);
        collapseTools=prefs.getBoolean("collapseTools",false);
        page=box(false);
        page.setBackgroundColor(BG);
        if (Build.VERSION.SDK_INT>=30) {
            getWindow().setDecorFitsSystemWindows(false);
            page.setOnApplyWindowInsetsListener((v,i)->{
                Insets a=i.getInsets(WindowInsets.Type.systemBars()|WindowInsets.Type.ime()|WindowInsets.Type.displayCutout());
                v.setPadding(a.left,a.top,a.right,a.bottom);
                return i;
            });
        }
        setContentView(page);
        String saved=prefs.getString("code","");
        if (saved.isEmpty()) pair(); else connect(saved);
        if (input!=null && b!=null) input.setText(b.getString("draft",""));
    }
    @Override protected void onSaveInstanceState(Bundle out) {
        if (connection!=null) out.putString("draft",input.getText().toString());
        super.onSaveInstanceState(out);
    }
    void pair() {
        connection=null;
        online=pending=busy=false;
        chat=""; pos=0;
        page.removeAllViews();
        ScrollView s=new ScrollView(this);
        s.setFillViewport(true);
        page.addView(s,FULL,FULL);
        LinearLayout card=box(false);
        pad(card,26,28); s.addView(card);
        card.addView(logo(52));
        TextView h=label("Connect to Codebender",26,FG);
        h.setTypeface(Typeface.DEFAULT_BOLD); pad(h,0,18); card.addView(h);
        card.addView(label("Run companion.py in your project on the computer running Codebender. Keep both devices on the same private network or VPN.",16,MUTED));
        TextView k=label("PRIVATE PAIRING CODE",12,MINT);
        k.setLetterSpacing(.1f); pad(k,0,18); card.addView(k);
        EditText e=field("Paste code from your computer");
        e.setInputType(InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_VARIATION_PASSWORD);
        e.setSingleLine(true); card.addView(e,FULL,WRAP);
        TextView go=button("Connect  →","Connect",v->{
            String c=e.getText().toString().trim();
            try { new Connection(c); connect(c); }
            catch(Exception ex) { e.setError("Paste the entire pairing code"); }
        });
        go.setTextSize(16); go.setTextColor(BG); round(go,MINT,24);
        LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(FULL,dp(52));
        lp.topMargin=dp(18); card.addView(go,lp);
        if (prefs.contains("code")) {
            TextView back=button("Return to chat","Return to chat",v->connect(prefs.getString("code","")));
            back.setTextSize(15); card.addView(back,FULL,dp(54));
        }
    }
    void connect(String c) {
        try { connection=new Connection(c); }
        catch(Exception ex) { pair(); return; }
        code=c;
        page.removeAllViews();
        LinearLayout bar=box(true); pad(bar,16,10); page.addView(bar,FULL,WRAP);
        bar.addView(logo(34));
        LinearLayout name=box(false); pad(name,12,0);
        title=label("Codebender",17,FG); title.setTypeface(Typeface.DEFAULT_BOLD);
        title.setSingleLine(); title.setEllipsize(TextUtils.TruncateAt.END);
        state=label("Connecting…",12,MUTED);
        model=label("",11,MINT);
        model.setSingleLine(); model.setEllipsize(TextUtils.TruncateAt.END);
        model.setContentDescription("Active model. Tap to change.");
        model.setVisibility(View.GONE);
        model.setOnClickListener(v->pickModel());
        name.addView(title); name.addView(state); name.addView(model);
        bar.addView(name,new LinearLayout.LayoutParams(0,WRAP,1));
        plus=button("＋","New chat",v->new AlertDialog.Builder(this).setTitle("Start a new chat?")
            .setMessage("This clears the conversation on the companion. Files stay as they are.")
            .setNegativeButton("Cancel",null).setPositiveButton("New chat",(d,i)->act("new")).show());
        bar.addView(plus,dp(48),dp(48));
        bar.addView(button("⋮","Connection options",v->menu(v)),dp(48),dp(48));
        View line=new View(this); line.setBackgroundColor(EDGE); page.addView(line,FULL,dp(1));
        scroll=new ScrollView(this); scroll.setFillViewport(true);
        feed=box(false); feed.setGravity(Gravity.TOP); pad(feed,18,14);
        scroll.addView(feed);
        page.addView(scroll,new LinearLayout.LayoutParams(FULL,0,1));
        LinearLayout bottom=box(true); pad(bottom,12,12);
        input=field("Message Codebender");
        input.setMaxLines(6); input.setFilters(new InputFilter[]{new InputFilter.LengthFilter(LineSelection.LIMIT)});
        input.setInputType(InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_FLAG_MULTI_LINE|InputType.TYPE_TEXT_FLAG_CAP_SENTENCES);
        bottom.addView(input,new LinearLayout.LayoutParams(0,WRAP,1));
        send=button("↑","Send",v->act(busy?"stop":"send"));
        LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(dp(48),dp(48));
        lp.leftMargin=dp(8); bottom.addView(send,lp); page.addView(bottom,FULL,WRAP);
        scroll.addOnLayoutChangeListener((v,l,t,r,b,ol,ot,or,ob)->{
            if (feed.getHeight()-scroll.getScrollY()<=ob-ot+dp(90)) bottom();
        });
        reset(); status(); poll(0);
    }
    void menu(View v) {
        PopupMenu m=new PopupMenu(this,v);
        m.getMenu().add("Sessions").setEnabled(online&&!busy&&!pending)
            .setOnMenuItemClickListener(i->{pickSessions();return true;});
        m.getMenu().add("Session event log").setOnMenuItemClickListener(i->{showLog();return true;});
        m.getMenu().add("Briev files").setEnabled(online && connection!=null)
            .setOnMenuItemClickListener(i->{new SourceReader(this).open();return true;});
        m.getMenu().add("Choose model").setEnabled(online&&!busy&&!pending).setOnMenuItemClickListener(i->{pickModel();return true;});
        m.getMenu().add("Collapse tool calls").setCheckable(true).setChecked(collapseTools)
            .setOnMenuItemClickListener(i->{
                collapseTools=!collapseTools;
                prefs.edit().putBoolean("collapseTools",collapseTools).apply();
                for(ToolGroup group:groups) {
                    group.expanded=false;
                    group.render();
                }
                return true;
            });
        m.getMenu().add("Pair computer").setOnMenuItemClickListener(i->{pair();return true;});
        m.getMenu().add("Forget connection").setOnMenuItemClickListener(i->{
            prefs.edit().remove("code").apply(); pair(); return true;
        });
        m.show();
    }
    // modelName — the short label for a model id: the part after the provider
    // prefix ("chatgpt/gpt-5" -> "gpt-5"). Keeps the header chip to one line.
    static String modelName(String id) {
        if(id==null) return "";
        int slash=id.lastIndexOf('/');
        return slash>=0&&slash+1<id.length()?id.substring(slash+1):id;
    }
    // showModel — paint the active-model chip. Hidden until the companion has
    // reported a model (so an offline start does not show a stale blank chip).
    void showModel(String id) {
        if(id==null||id.isEmpty()) return;
        activeModel=id;
        model.setText(modelName(id));
        model.setVisibility(View.VISIBLE);
    }
    // pickModel — ask the companion for the available provider catalogs, then let
    // the user choose. The list and the active id both come from the companion;
    // selecting one persists it (shared with the TUI's saved model) and updates
    // the chip. A failure (no signed-in profile, relay down) is shown verbatim.
    void pickModel() {
        final Connection c=connection;
        if(c==null||!online||pending||busy) return;
        pending=true; status();
        actions.execute(()->{
            try {
                JSONObject result=c.post(request("models"));
                JSONArray names=result.optJSONArray("models");
                final String[] ids=new String[names==null?0:names.length()];
                for(int i=0;i<ids.length;i++) ids[i]=names.optString(i);
                final String active=result.optString("model",activeModel);
                runOnUiThread(()->{
                    if(c!=connection) return;
                    pending=false; status();
                    chooseFromList(c,active,ids);
                });
            } catch(Exception e) {
                runOnUiThread(()->{
                    if(c!=connection) return;
                    pending=false; status();
                    Toast.makeText(this,e.getMessage()==null?"Couldn’t load models":e.getMessage(),
                        Toast.LENGTH_LONG).show();
                });
            }
        });
    }
    // chooseFromList — a single-choice dialog over the catalog. Selecting an id
    // is confirmed by a second request; the chip updates only on success.
    void chooseFromList(Connection c,String active,String[] ids) {
        if(ids.length==0) { Toast.makeText(this,"No models available for this profile.",Toast.LENGTH_LONG).show(); return; }
        ModelMenu menu=new ModelMenu(ids);
        LinearLayout panel=new LinearLayout(this);
        panel.setOrientation(LinearLayout.VERTICAL);
        panel.setFocusableInTouchMode(true);
        EditText search=new EditText(this);
        search.setSingleLine(); search.setHint("Search models");
        panel.addView(search);
        ListView list=new ListView(this);
        panel.addView(list);
        TextView empty=new TextView(this);
        empty.setText("No matching models"); pad(empty,16,12);
        panel.addView(empty); list.setEmptyView(empty);
        AlertDialog dialog=new AlertDialog.Builder(this).setTitle("Choose model")
            .setView(panel).setNegativeButton("Cancel",null).create();
        ArrayList<String> rows=new ArrayList<>();
        ArrayAdapter<String> labels=new ArrayAdapter<>(this,android.R.layout.simple_list_item_1);
        list.setAdapter(labels);
        Runnable refresh=()->{
            rows.clear(); rows.addAll(menu.rows());
            labels.setNotifyOnChange(false); labels.clear();
            for(String row:rows) {
                int slash=row.indexOf('/');
                labels.add(slash<0?(menu.open(row)?"▾ ":"▸ ")+row:
                    (row.equals(active)?"✓  ":"     ")+row.substring(slash+1));
            }
            labels.notifyDataSetChanged();
        };
        search.addTextChangedListener(new TextWatcher(){
            public void beforeTextChanged(CharSequence s,int start,int count,int after) {}
            public void onTextChanged(CharSequence s,int start,int before,int count) {
                menu.filter(s.toString()); refresh.run(); list.setSelection(0);
            }
            public void afterTextChanged(Editable s) {}
        });
        list.setOnItemClickListener((parent,view,pos,item)->{
            String row=rows.get(pos);
            if(row.indexOf('/')<0) { menu.toggle(row); refresh.run(); }
            else dismissModelDialog(dialog,c,row);
        });
        refresh.run(); dialog.show();
    }
    void dismissModelDialog(android.content.DialogInterface d,Connection c,String id) {
        d.dismiss();
        if(id.equals(activeModel)) return;
        try {
            JSONObject req=request("model").put("model",id);
            pending=true; status();
            actions.execute(()->{
                try {
                    c.post(req);
                    runOnUiThread(()->{
                        if(c!=connection) return;
                        pending=false; showModel(id); status();
                    });
                } catch(Exception e) {
                    runOnUiThread(()->{
                        if(c!=connection) return;
                        pending=false; status();
                        Toast.makeText(this,e.getMessage()==null?"Couldn’t switch model":e.getMessage(),
                            Toast.LENGTH_LONG).show();
                    });
                }
            });
        } catch(JSONException e) { pending=false; status(); }
    }
    void showLog() {
        LinearLayout body=box(false);
        ListView list=new ListView(this);
        TextView empty=label("No events yet. Send a message to start the log.",16,MUTED);
        pad(empty,20,16); body.addView(empty); body.addView(list,FULL,WRAP);
        list.setEmptyView(empty);
        logRows=new BaseAdapter() {
            public int getCount() { return log.entries.size(); }
            public EventLog.Entry getItem(int i) { return log.entries.get(i); }
            public long getItemId(int i) { return i; }
            public View getView(int i,View recycled,ViewGroup parent) {
                LinearLayout row=(LinearLayout)recycled;
                if(row==null) {
                    row=box(false); pad(row,20,10);
                    row.addView(label("",16,FG));
                    TextView sub=label("",14,MUTED); sub.setMaxLines(2); sub.setEllipsize(TextUtils.TruncateAt.END); row.addView(sub);
                }
                EventLog.Entry e=getItem(i);
                ((TextView)row.getChildAt(0)).setText((i+1)+".  "+e.title);
                TextView sub=(TextView)row.getChildAt(1);
                String preview=e.preview(); sub.setText(preview); sub.setVisibility(preview.isEmpty()?View.GONE:View.VISIBLE);
                return row;
            }
        };
        list.setAdapter(logRows);
        list.setOnItemClickListener((p,v,i,id)->{
            EventLog.Entry e=log.entries.get(i);
            TextView detail=label(e.detail(),16,FG); pad(detail,20,14); detail.setTextIsSelectable(true);
            ScrollView pane=new ScrollView(this); pane.addView(detail);
            detailDialog=new AlertDialog.Builder(this).setTitle(e.title).setView(pane).setPositiveButton("Back",null).show();
            detailDialog.setOnDismissListener(d->detailDialog=null);
        });
        logDialog=new AlertDialog.Builder(this).setTitle("Session event log").setView(body).setPositiveButton("Close",null).show();
        logDialog.setOnDismissListener(d->{logRows=null; logDialog=null;});
    }
    void reset() {
        if(detailDialog!=null) detailDialog.dismiss();
        if(logDialog!=null) logDialog.dismiss();
        log.clear();
        feed.removeAllViews(); tools.clear(); answer=null;
        groups.clear(); currentGroup=null;
        LinearLayout intro=box(false);
        intro.setGravity(Gravity.CENTER); intro.addView(logo(46));
        TextView h=label("What are we building?",22,FG);
        pad(h,0,22); intro.addView(h);
        for (String prompt:new String[]{"Explain this project","Review my changes","Find and run the tests"}) {
            TextView chip=button(prompt,prompt,v->{input.setText(prompt);input.setSelection(prompt.length());input.requestFocus();});
            chip.setTextSize(15); chip.setTextColor(FG); round(chip,PANEL,24); pad(chip,18,12);
            LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(WRAP,dp(48)); lp.bottomMargin=dp(10);
            intro.addView(chip,lp);
        }
        welcome=intro; feed.addView(intro,new LinearLayout.LayoutParams(FULL,WRAP,1));
        working=label("●   Working…",14,MINT); pad(working,0,12); working.setVisibility(View.GONE);
        feed.addView(working);
    }
    void add(View row,boolean right) {
        LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(right?WRAP:FULL,WRAP);
        lp.gravity=right?Gravity.END:Gravity.START; lp.topMargin=dp(10);
        if (right) lp.leftMargin=dp(36);
        feed.addView(row,feed.getChildCount()-1,lp);
    }
    class ToolGroup extends ToolRun {
        final TextView toggle=label("",14,MUTED);
        final LinearLayout cards=box(false);
        ToolGroup() {
            LinearLayout row=box(false);
            pad(toggle,14,15);
            toggle.setFocusable(true);
            toggle.setOnClickListener(v->{ expanded=!expanded; render(); });
            row.addView(toggle,FULL,WRAP);
            row.addView(cards,FULL,WRAP);
            add(row,false);
            groups.add(this);
        }
        void append(View card) {
            LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(FULL,WRAP);
            if(calls>0) lp.topMargin=dp(10);
            cards.addView(card,lp);
            calls++;
            render();
        }
        void render() {
            toggle.setVisibility(collapseTools?View.VISIBLE:View.GONE);
            cards.setVisibility(!collapseTools||expanded?View.VISIBLE:View.GONE);
            String count=summary();
            toggle.setText((expanded?"⌄   ":"›   ")+count);
            toggle.setContentDescription((expanded?"Collapse ":"Expand ")+count);
            toggle.setTextColor(failures>0?RED:MUTED);
        }
    }
    class Tool {
        final ToolGroup group;
        TextView header, body;
        String name;
        Tool(JSONObject e) {
            LinearLayout card=box(false); round(card,PANEL,14);
            JSONObject args=e.optJSONObject("args");
            name=e.optString("name");
            if(args!=null) name+="  "+args.optString("path",args.optString("command",""));
            header=label("›   "+name,14,MINT); pad(header,14,15);
            header.setSingleLine(); header.setEllipsize(TextUtils.TruncateAt.END);
            body=label(e.optString("args"),13,FG); pad(body,14,12);
            body.setTypeface(Typeface.MONOSPACE); body.setTextIsSelectable(true);
            body.setVisibility(View.GONE);
            header.setOnClickListener(v->body.setVisibility(body.getVisibility()==View.GONE?View.VISIBLE:View.GONE));
            card.addView(header,FULL,WRAP); card.addView(body,FULL,WRAP);
            if(currentGroup==null) currentGroup=new ToolGroup();
            group=currentGroup;
            group.append(card);
        }
        void finish(JSONObject e) {
            // Stored transcripts contain output but no success flag.
            boolean ok=e.optBoolean("ok",true);
            String mark=!e.has("ok")?"":(ok?"✓   ":"!   ");
            header.setText(mark+name+"    ⌄"); header.setTextColor(ok?MUTED:RED);
            body.append("\n\n"+e.optString("output"));
            if(!ok) {
                body.setVisibility(View.VISIBLE);
                group.failures++;
                group.render();
            }
        }
    }
    // Keep deltas cheap. Format only once when the text block is complete.
    static final Pattern MARKUP=Pattern.compile(
        "`([^`\\n]+)`|\\*\\*(.+?)\\*\\*");
    void formatProse(TextView view,String text) {
        Matcher m=MARKUP.matcher(text);
        SpannableStringBuilder out=new SpannableStringBuilder();
        int last=0;
        while(m.find()) {
            out.append(text,last,m.start());
            int start=out.length();
            boolean bold=m.group(2)!=null;
            out.append(m.group(bold?2:1));
            if(out.length()>start) {
                out.setSpan(bold?new StyleSpan(Typeface.BOLD):new TypefaceSpan("monospace"),
                    start,out.length(),Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
                if(!bold) out.setSpan(new BackgroundColorSpan(PANEL),start,out.length(),
                    Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
            }
            last=m.end();
        }
        if(last>0) view.setText(out.append(text,last,text.length()));
    }
    View codeCard(ChatBlock block) {
        boolean briev=block.isBriev();
        LinearLayout card=box(false);
        round(card,PANEL,14); pad(card,12,10);
        LinearLayout bar=box(true);
        String title=briev?"Briev":block.language.isEmpty()?"Code":block.language;
        TextView name=label(title,13,MINT);
        name.setSingleLine(); name.setEllipsize(TextUtils.TruncateAt.END);
        bar.addView(name,new LinearLayout.LayoutParams(0,WRAP,1));
        TextView copy=button("Copy","Copy code",v->{
            getSystemService(android.content.ClipboardManager.class).setPrimaryClip(ClipData.newPlainText(title,block.text));
            if(Build.VERSION.SDK_INT<33) Toast.makeText(this,"Code copied",Toast.LENGTH_SHORT).show();
        });
        copy.setTextSize(14); copy.setTextColor(MINT);
        bar.addView(copy,dp(60),dp(44));
        card.addView(bar,FULL,WRAP);
        TextView code=label("",prefs.getInt("sourceSize",14),FG);
        code.setTypeface(Typeface.MONOSPACE); code.setTextIsSelectable(true);
        SpannableString styled=new SpannableString(block.text);
        if(briev) Briev.highlight(block.text,(start,end,color)->styled.setSpan(
            new ForegroundColorSpan(color),start,end,Spanned.SPAN_EXCLUSIVE_EXCLUSIVE));
        code.setText(styled);
        HorizontalScrollView lines=new HorizontalScrollView(this);
        lines.addView(code,WRAP,WRAP);
        card.addView(lines,FULL,WRAP);
        return card;
    }
    void finishMessage(TextView original,boolean user) {
        String text=original.getText().toString();
        List<ChatBlock> parts=ChatBlock.parse(text);
        if(parts.size()==1 && parts.get(0).language==null) {
            if(!user) formatProse(original,text);
            return;
        }
        feed.removeView(original);
        LinearLayout message=box(false);
        if(user) { round(message,0xff293a35,20); pad(message,10,8); }
        for(ChatBlock part:parts) {
            View row;
            if(part.language!=null) row=codeCard(part);
            else {
                String prose=part.text.replaceAll("^[\\r\\n]+|[\\r\\n]+$","");
                if(prose.isEmpty()) continue;
                TextView body=label(prose,16,FG); body.setTextIsSelectable(true);
                if(!user) formatProse(body,prose);
                row=body;
            }
            LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(FULL,WRAP);
            if(message.getChildCount()>0) lp.topMargin=dp(10);
            message.addView(row,lp);
        }
        add(message,user);
    }
    void event(JSONObject e) {
        log.add(e);
        welcome.setVisibility(View.GONE);
        String kind=e.optString("type"), id=e.optString("id");
        if(currentGroup!=null && ToolRun.endsRun(kind)) currentGroup=null;
        if(kind.equals("assistant_delta")) {
            if(answer==null) {
                answer=label("",16,FG); answer.setTextIsSelectable(true); pad(answer,0,6); add(answer,false);
            }
            answer.append(e.optString("text")); return;
        }
        if(answer!=null) finishMessage(answer,false);
        answer=null;
        switch(kind) {
            case "user":
                TextView bubble=label(e.optString("text"),16,FG); bubble.setTextIsSelectable(true);
                round(bubble,0xff293a35,20); pad(bubble,16,12); add(bubble,true);
                finishMessage(bubble,true); break;
            case "tool_call": tools.put(id,new Tool(e)); break;
            case "tool_result":
                Tool tool=tools.remove(id);
                if(tool!=null) tool.finish(e);
                else {
                    currentGroup=null;
                    add(label(e.optString("output"),14,MUTED),false);
                }
                break;
            case "error": add(label(e.optString("message"),15,RED),false); break;
            case "turn_end":
                String reason=e.optString("reason");
                JSONObject tokens=e.optJSONObject("tokens");
                String info=reason.equals("stop")?"Done":reason;
                if(tokens!=null) info+="   ·   "+tokens.optInt("in")+" in  /  "+tokens.optInt("out")+" out";
                add(label(info,12,MUTED),false); tools.clear(); break;
        }
    }
    void bottom() { scroll.post(()->scroll.scrollTo(0,feed.getHeight())); }
    void status() {
        state.setText(online?(busy?"●  Working":"●  Connected"):"Offline · retrying");
        state.setTextColor(online?MINT:MUTED);
        working.setVisibility(busy?View.VISIBLE:View.GONE);
        send.setText(busy?"■":"↑"); send.setContentDescription(busy?"Stop":"Send");
        send.setTextColor(BG); round(send,MINT,24);
        send.setEnabled(online&&!pending); send.setAlpha(send.isEnabled()?1f:.4f);
        plus.setEnabled(online&&!pending&&!busy); plus.setAlpha(plus.isEnabled()?1f:.4f);
        boolean pick=online&&!pending&&!busy;
        model.setEnabled(pick); model.setAlpha(pick?1f:.5f);
    }
    JSONObject request(String op) {
        try { return new JSONObject().put("op",op).put("chat",chat).put("pos",pos).put("busy",busy); }
        catch(JSONException e) { throw new IllegalStateException(e); }
    }
    void pickSessions() {
        Connection c=connection;
        if(c==null||pending||busy||!online) return;
        JSONObject req=request("sessions");
        pending=true; status();
        actions.execute(()->{
            try {
                JSONObject result=c.post(req);
                JSONArray rows=result.getJSONArray("sessions");
                String[] ids=new String[rows.length()], labels=new String[rows.length()];
                for(int i=0;i<ids.length;i++) {
                    JSONObject row=rows.getJSONObject(i);
                    ids[i]=row.getString("id");
                    labels[i]=row.getString("title")+" — "+ids[i];
                }
                runOnUiThread(()->{
                    if(c!=connection) return;
                    pending=false; status();
                    if(!active||!chat.equals(req.optString("chat"))) return;
                    int checked=java.util.Arrays.asList(ids).indexOf(result.optString("session"));
                    ArrayAdapter<String> sessions=new ArrayAdapter<String>(this,
                            android.R.layout.select_dialog_singlechoice,labels) {
                        @Override public View getView(int position,View convertView,ViewGroup parent) {
                            TextView row=(TextView)super.getView(position,convertView,parent);
                            row.setSingleLine(true);
                            row.setEllipsize(TextUtils.TruncateAt.END);
                            return row;
                        }
                    };
                    new AlertDialog.Builder(this)
                        .setTitle(ids.length==0?"No saved sessions":"Sessions")
                        .setSingleChoiceItems(sessions,checked,(d,i)->{
                            d.dismiss();
                            if(c==connection&&!busy&&chat.equals(req.optString("chat"))) act("resume",ids[i]);
                        })
                        .setNegativeButton("Cancel",null).show();
                });
            } catch(Exception e) {
                runOnUiThread(()->{
                    if(c!=connection) return;
                    pending=false; status();
                    Toast.makeText(this,"Couldn’t load sessions",Toast.LENGTH_LONG).show();
                });
            }
        });
    }
    void act(String op) { act(op,null); }
    void act(String op,String session) {
        act(op,session,input.getText().toString(),null);
    }
    void act(String op,String session,String draft,Runnable onSent) {
        if(pending||!online) return;
        JSONObject req=request(op);
        if(session!=null) {
            try { req.put("session",session); } catch(JSONException e) { return; }
        }
        if(op.equals("send")) {
            if(draft.trim().isEmpty()) return;
            try { req.put("text",draft); } catch(JSONException e) { return; }
            bottom();
        }
        Connection c=connection; pending=true; status();
        actions.execute(()->{
            try {
                c.post(req);
                runOnUiThread(()->{
                    if(c!=connection) return;
                    if(onSent!=null) onSent.run();
                    else if(op.equals("send")&&draft.equals(input.getText().toString())) input.setText("");
                    pending=false; status();
                });
            } catch(Exception e) {
                runOnUiThread(()->{
                    if(c!=connection) return;
                    pending=false; status();
                    Toast.makeText(this,"Couldn’t confirm. Check the chat before retrying.",Toast.LENGTH_LONG).show();
                });
            }
        });
    }
    void poll(int delay) {
        Connection c=connection;
        if(!active||c==null) return;
        int ticket=generation;
        JSONObject req=request("poll");
        poller.execute(()->{
            try {
                Thread.sleep(delay);
                if(ticket!=generation||!active||connection!=c) return;
                JSONObject result=c.post(req);
                runOnUiThread(()->{
                    if(ticket!=generation||connection!=c||!active) return;
                    online=true;
                    if(!code.equals(prefs.getString("code",""))) prefs.edit().putString("code",code).apply();
                    String current=result.optString("chat");
                    boolean follow=feed.getHeight()-scroll.getScrollY()-scroll.getHeight()<dp(90);
                    if(!current.equals(chat)) {reset(); chat=current; follow=true;}
                    title.setText(result.optString("root","Codebender"));
                    // The companion owns the active model; mirror it every poll
                    // so a switch made elsewhere (or a saved default) is visible.
                    showModel(result.optString("model",""));
                    JSONArray events=result.optJSONArray("events");
                    for(int i=0;i<events.length();i++) event(events.optJSONObject(i));
                    if(events.length()>0 && logRows!=null) logRows.notifyDataSetChanged();
                    pos=result.optInt("pos"); busy=result.optBoolean("busy");
                    status(); if(follow) bottom(); poll(35);
                });
            } catch(Exception ex) {
                runOnUiThread(()->{
                    if(ticket!=generation||connection!=c||!active) return;
                    online=false; status();
                    state.setText("Retrying · tap to pair");
                    state.setOnClickListener(v->{if(!online) pair();});
                    poll(2500);
                });
            }
        });
    }
    @Override protected void onStart() { super.onStart(); active=true; poll(0); }
    @Override protected void onStop() { generation++; active=false; super.onStop(); }
    @Override protected void onDestroy() {
        connection=null; poller.shutdownNow(); actions.shutdownNow(); super.onDestroy();
    }
}
