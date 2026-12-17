package io.odecode.mobile;

import android.app.Dialog;
import android.graphics.Typeface;
import android.text.*;
import android.text.style.*;
import android.view.*;
import android.widget.*;
import java.util.*;
import org.json.*;
import static io.odecode.mobile.MainActivity.*;

final class SourceReader {
    private final MainActivity app;
    private final Connection connection;
    private Dialog filesDialog;

    SourceReader(MainActivity app) {
        this.app=app;
        connection=app.connection;
    }

    private Dialog screen(String title,LinearLayout body) {
        Dialog dialog=new Dialog(app,android.R.style.Theme_Material_NoActionBar);
        body.setBackgroundColor(BG);
        body.setFitsSystemWindows(true);
        LinearLayout bar=app.box(true);
        bar.addView(app.button("‹","Back",v->dialog.dismiss()),app.dp(48),app.dp(52));
        TextView name=app.label(title,16,MINT);
        name.setSingleLine();
        name.setEllipsize(TextUtils.TruncateAt.START);
        bar.addView(name,new LinearLayout.LayoutParams(0,WRAP,1));
        body.addView(bar,FULL,WRAP);
        dialog.setContentView(body);
        dialog.getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE
            |WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN);
        dialog.show();
        return dialog;
    }

    private EditText search(String hint) {
        EditText field=app.field(hint);
        field.setSingleLine();
        field.setInputType(InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        field.setImeOptions(android.view.inputmethod.EditorInfo.IME_ACTION_DONE);
        return field;
    }

    private void watch(EditText field,Runnable update) {
        field.addTextChangedListener(new TextWatcher() {
            public void beforeTextChanged(CharSequence s,int start,int count,int after) {}
            public void onTextChanged(CharSequence s,int start,int before,int count) {}
            public void afterTextChanged(Editable s) { update.run(); }
        });
    }

    private void failure(Dialog dialog,TextView status,Exception error) {
        app.runOnUiThread(()->{
            if(dialog.isShowing() && connection==app.connection)
                status.setText(error instanceof Connection.Rejected ? error.getMessage()
                    : "Could not load source. Check the connection and companion version.");
        });
    }

    void open() {
        LinearLayout body=app.box(false);
        Dialog dialog=screen("Briev files",body);
        filesDialog=dialog;
        EditText filter=search("Filter by file or folder");
        body.addView(filter,FULL,WRAP);
        TextView status=app.label("Finding .bv files…",14,MUTED);
        app.pad(status,16,10);
        body.addView(status);
        ListView list=new ListView(app);
        body.addView(list,new LinearLayout.LayoutParams(FULL,0,1));
        app.poller.execute(()->{
            try {
                JSONArray paths=connection.post(new JSONObject().put("op","briev_files")).getJSONArray("paths");
                List<String> files=new ArrayList<>();
                for(int i=0;i<paths.length();i++) files.add(paths.getString(i));
                app.runOnUiThread(()->{
                    if(!dialog.isShowing() || connection!=app.connection) return;
                    ArrayAdapter<String> rows=new ArrayAdapter<>(app,android.R.layout.simple_list_item_1);
                    list.setAdapter(rows);
                    list.setOnItemClickListener((p,v,i,id)->read(rows.getItem(i)));
                    Runnable update=()->{
                        String query=filter.getText().toString().toLowerCase(Locale.ROOT);
                        rows.setNotifyOnChange(false);
                        rows.clear();
                        for(String path:files)
                            if(path.toLowerCase(Locale.ROOT).contains(query)) rows.add(path);
                        rows.notifyDataSetChanged();
                        status.setText(files.isEmpty() ? "No .bv files in this project"
                            : rows.getCount()+" of "+files.size()+" files");
                    };
                    watch(filter,update);
                    update.run();
                });
            } catch(Exception e) { failure(dialog,status,e); }
        });
    }

    private void read(String path) {
        LinearLayout body=app.box(false);
        Dialog dialog=screen(path,body);
        TextView status=app.label("Opening source…",15,MUTED);
        app.pad(status,16,12);
        body.addView(status);
        app.poller.execute(()->{
            try {
                JSONObject req=new JSONObject().put("op","briev_source").put("path",path);
                String source=connection.post(req).getString("source").replace("\r\n","\n");
                Lines lines=new Lines(source);
                app.runOnUiThread(()->{
                    if(!dialog.isShowing() || connection!=app.connection) return;
                    if(source.isEmpty()) { status.setText("Empty file"); return; }
                    body.removeView(status);
                    lines.show(body,path,dialog);
                });
            } catch(Exception e) { failure(dialog,status,e); }
        });
    }

    // Only create views for visible lines. Split spans across line boundaries
    // after lexing so multiline comments and strings keep their colors.
    private final class Lines extends BaseAdapter {
        final String[] text;
        final LineSelection selection=new LineSelection();
        TextView summary,clear,ask;
        String prompt="";
        final SpannableStringBuilder[] styled;
        final List<Integer> hits=new ArrayList<>();
        int current, size=app.prefs.getInt("sourceSize",14);
        String query="";

        Lines(String source) {
            text=source.split("\n",-1);
            styled=new SpannableStringBuilder[text.length];
            for(int i=0;i<text.length;i++) styled[i]=new SpannableStringBuilder(text[i]);
            Briev.highlight(source,new Briev.Paint() {
                int row,offset;
                public void span(int start,int end,int color) {
                    while(offset<end) {
                        int limit=offset+text[row].length();
                        if(start<limit && offset<limit)
                            styled[row].setSpan(new ForegroundColorSpan(color),
                                Math.max(0,start-offset),Math.min(limit,end)-offset,Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
                        if(end<=limit) break;
                        offset=limit+1;
                        row++;
                    }
                }
            });
        }

        public int getCount() { return text.length; }
        public String getItem(int i) { return text[i]; }
        public long getItemId(int i) { return i; }

        public View getView(int i,View recycled,ViewGroup parent) {
            LinearLayout row=(LinearLayout)recycled;
            if(row==null) {
                row=app.box(true);
                row.setGravity(Gravity.TOP);
                TextView number=app.label("",12,MUTED);
                number.setTypeface(Typeface.MONOSPACE);
                number.setGravity(Gravity.END|Gravity.TOP);
                number.setMinHeight(app.dp(32));
                app.pad(number,6,4);
                row.addView(number,WRAP,FULL);
                TextView code=app.label("",size,FG);
                code.setTypeface(Typeface.MONOSPACE);
                code.setTextIsSelectable(true);
                code.setBreakStrategy(Layout.BREAK_STRATEGY_SIMPLE);
                code.setTextDirection(View.TEXT_DIRECTION_LTR);
                code.setPadding(0,app.dp(4),app.dp(8),app.dp(4));
                row.addView(code,FULL,WRAP);
            }
            TextView number=(TextView)row.getChildAt(0), code=(TextView)row.getChildAt(1);
            number.setTextSize(size-2);
            number.setWidth(Math.max(app.dp(48),(int)Math.ceil(number.getPaint().measureText(""+getCount()))+app.dp(16)));
            number.setText(""+(i+1));
            boolean selected=selection.contains(i);
            number.setSelected(selected);
            number.setTextColor(selected?MINT:MUTED);
            number.setContentDescription((selected?"Deselect":"Select")+" line "+(i+1));
            number.setOnClickListener(v->{ selection.toggle(i); updateSelection(); });
            number.setOnLongClickListener(v->{ selection.extend(i); updateSelection(); return true; });
            code.setTextSize(size);
            if(!hits.isEmpty() && hits.get(current)==i) {
                SpannableString marked=new SpannableString(styled[i]);
                for(int at=text[i].indexOf(query);at>=0;at=text[i].indexOf(query,at+query.length()))
                    marked.setSpan(new BackgroundColorSpan(0xff605023),at,at+query.length(),
                        Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
                code.setText(marked);
            } else code.setText(styled[i]);
            row.setBackgroundColor(selected ? 0xff20483e : !hits.isEmpty() && hits.get(current)==i ? EDGE : BG);
            return row;
        }

        void updateSelection() {
            int n=selection.count();
            summary.setText(n==0?"Tap a line number to select code":n+" selected · Hold another number for a range");
            clear.setVisibility(n==0?View.GONE:View.VISIBLE);
            ask.setTextColor(n==0?MUTED:MINT);
            notifyDataSetChanged();
        }

        void compose(String path,Dialog reader) {
            if(selection.count()==0) {
                Toast.makeText(app,"Tap a line number to select code. Hold another to select a range.",Toast.LENGTH_LONG).show();
                return;
            }
            String context=selection.context(path,text);
            if(context.length()>LineSelection.LIMIT-3) {
                Toast.makeText(app,"Select fewer lines to fit the 16,000 character limit",Toast.LENGTH_LONG).show();
                return;
            }
            String chat=app.chat;
            LinearLayout body=app.box(false);
            app.pad(body,12,8);
            EditText field=app.field("Explain or change this code…");
            field.setMaxLines(5);
            field.setText(prompt);
            field.setSelection(prompt.length());
            watch(field,()->prompt=field.getText().toString());
            body.addView(field,FULL,WRAP);
            ScrollView preview=new ScrollView(app);
            TextView excerpt=app.label(context,13,FG);
            excerpt.setTypeface(Typeface.MONOSPACE);
            app.pad(excerpt,4,10);
            preview.addView(excerpt);
            body.addView(preview,FULL,app.dp(140));
            android.app.AlertDialog dialog=new android.app.AlertDialog.Builder(app)
                .setTitle("Ask in current chat").setView(body)
                .setNegativeButton("Back",null).setPositiveButton("Send",null).show();
            dialog.getButton(android.app.AlertDialog.BUTTON_POSITIVE).setOnClickListener(v->{
                if(connection!=app.connection || !chat.equals(app.chat)) {
                    field.setError("Chat changed. Go back and reopen this prompt.");
                    return;
                }
                if(!app.online || app.busy || app.pending) {
                    field.setError("Wait for the chat to be connected and idle, then retry.");
                    return;
                }
                try {
                    String message=LineSelection.message(prompt,context);
                    app.act("send",null,message,()->{
                        dialog.dismiss();
                        reader.dismiss();
                        filesDialog.dismiss();
                    });
                } catch(IllegalArgumentException e) { field.setError(e.getMessage()); }
            });
        }

        void show(LinearLayout body,String path,Dialog reader) {
            ListView list=new ListView(app);
            list.setDivider(null);
            list.setAdapter(this);
            LinearLayout controls=app.box(true);
            EditText find=search("Find in file");
            controls.addView(find,new LinearLayout.LayoutParams(0,WRAP,1));
            TextView count=app.label("",13,MUTED);
            app.pad(count,4,0);
            controls.addView(count);
            for(int step:new int[]{-1,1}) {
                controls.addView(app.button(step<0?"↑":"↓",step<0?"Previous line":"Next line",v->{
                    if(hits.isEmpty()) return;
                    current=(current+step+hits.size())%hits.size();
                    jump(list,count);
                }),app.dp(48),app.dp(48));
            }
            LinearLayout bar=(LinearLayout)body.getChildAt(0);
            for(int step:new int[]{-1,1}) {
                TextView zoom=app.button(step<0?"A−":"A+",step<0?"Smaller text":"Larger text",v->{
                    size=Math.max(11,Math.min(24,size+step));
                    app.prefs.edit().putInt("sourceSize",size).apply();
                    notifyDataSetChanged();
                });
                zoom.setTextSize(17);
                bar.addView(zoom,app.dp(48),app.dp(48));
            }
            watch(find,()->{
                query=find.getText().toString();
                hits.clear();
                current=0;
                if(!query.isEmpty()) {
                    for(int i=0;i<text.length;i++)
                        if(text[i].contains(query)) hits.add(i);
                }
                jump(list,count);
            });
            body.addView(controls,FULL,WRAP);
            body.addView(list,new LinearLayout.LayoutParams(FULL,0,1));
            LinearLayout actions=app.box(true);
            summary=app.label("",13,MUTED);
            app.pad(summary,12,6);
            actions.addView(summary,new LinearLayout.LayoutParams(0,WRAP,1));
            clear=app.button("Clear","Clear selection",v->{ selection.clear(); updateSelection(); });
            ask=app.button("Ask →","Ask Codebender in current chat",v->compose(path,reader));
            for(TextView action:new TextView[]{clear,ask}) {
                action.setTextSize(16);
                actions.addView(action,app.dp(72),app.dp(48));
            }
            body.addView(actions,FULL,WRAP);
            updateSelection();
        }

        void jump(ListView list,TextView count) {
            count.setText(query.isEmpty()?"":hits.isEmpty()?"0":(current+1)+"/"+hits.size());
            notifyDataSetChanged();
            if(!hits.isEmpty()) list.setSelection(hits.get(current));
        }
    }
}
