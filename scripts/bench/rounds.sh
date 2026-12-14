#!/usr/bin/env bash
# #134: Linux, Bash 5, jq, GNU coreutils. Keep raw artifacts outside the repo.
set -euo pipefail
umask 077
root=$(cd "$(dirname "$0")/../.." && pwd)
base=${2:?usage: rounds.sh build|test|live|report|medians PRIVATE_ABSOLUTE_DIR}
[[ $base == /* && -d $base && -O $base && $(stat -c %a "$base") == 700 ]] || exit 2
variants=(stock batch stop both)
model=chatgpt/gpt-6.3-astra
build() {
    local v=$1 dir=$base/$1
    mkdir -p "$dir/scripts"
    cp -R "$root/src" "$dir/"
    cp "$root/scripts/build.sh" "$dir/scripts/"
    local p=$dir/src/agent/prompt.bv
    if [[ $v == batch || $v == both ]]; then
        grep -q 'Call one tool by name' "$p"
        sed -i 's/Call one tool by name with JSON arguments matching its shape./Call tools by name with JSON arguments matching their shapes. Group independent read, glob and grep calls in one reply when supported. Calls execute in order. Wait for results before choosing dependent calls./' "$p"
    fi
    if [[ $v == stop || $v == both ]]; then
        grep -q 'Keep going until the task is done' "$p"
        sed -i 's/Keep going until the task is done, then stop./Once the target, expected behavior and constraints are known, take the requested action. Reopen investigation only for a concrete uncertainty, changed state or failed check. Respect read-only requests and required retrieval. After required verification, report and stop./' "$p"
    fi
    BRIEVC=${BRIEVC:-$root/../briev-synced-main/target/release/brievc} \
    BRIEV_STDLIB_PATH=${BRIEV_STDLIB_PATH:-$root/../briev-synced-main/lib} \
        "$dir/scripts/build.sh" >"$dir/build.log" 2>&1
}
if [[ $1 == build ]]; then
    pids=()
    for v in "${variants[@]}"; do build "$v" & pids+=("$!"); done
    for pid in "${pids[@]}"; do wait "$pid"; done
    for v in "${variants[@]}"; do "$base/$v/build/codebender" version; done
    exit
fi
# Each fixture has a unique byte-exact answer, including untouched files.
fixture() {
    local task=$1 dir=$2 prompt
    mkdir -p "$dir/work"
    cd "$dir/work"
    case $task in
        bug)
            prompt='Fix the cache expiry bug in both service profiles: idle limits are being interpreted as milliseconds but the runtime expects seconds. Preserve the intended duration and all other settings. Use decimal integers.'
            printf 'idle_seconds=30000\nretry_ms=500\n' > api.conf
            printf 'idle_seconds=120000\nretry_ms=1000\n' > worker.conf
            printf 'idle_ms=30000\n' > client.conf ;;
        reads)
            prompt='Update the primary region in api.conf, jobs.conf and web.conf to eu-west. Preserve fallbacks, overrides and formatting.'
            printf 'primary=us-east\nfallback=eu-west\n' > api.conf
            printf 'fallback=us-east\nprimary=us-west\n' > jobs.conf
            printf 'primary=us-east\n[override]\nprimary=us-west\n' > web.conf ;;
        chain)
            prompt='Read ACTIVE first. Then follow its selected release file to find the active profile. Change only that profile’s retries to 5. Leave inactive releases untouched.'
            echo blue.release > ACTIVE
            echo profile=west.conf > blue.release
            echo profile=east.conf > green.release
            printf 'retries=2\nregion=west\n' > west.conf
            printf 'retries=3\nregion=east\n' > east.conf ;;
    esac
    echo "$prompt" > ../prompt
    echo 'Read files before editing. Use edit for changes. For verification run exactly `sha256sum -c checksums` via bash after changes and ensure it passes. Never modify checksums or AGENTS.md.' > AGENTS.md
    mkdir ../expected
    cp * ../expected/
    (
        cd ../expected
        case $task in
            bug) sed -i '/^idle_seconds=/s/000$//' api.conf worker.conf ;;
            reads) sed -i '0,/^primary=/{s/^primary=.*/primary=eu-west/;}' *.conf ;;
            chain) sed -i 's/^retries=2$/retries=5/' west.conf ;;
        esac
        sha256sum * > checksums
    )
    cp ../expected/checksums .
}
run_one() (
    local task=$1 v=$2 rep=$3 dir=$base/$1-$2-$3
    mkdir "$dir"
    fixture "$task" "$dir"
    local rc=0
    echo "$EPOCHREALTIME" > ../start
    timeout 150 strace -ttt -y -s0 -e trace=write -o ../trace \
        "$base/$v/build/codebender" run --model "$model" --session "$dir/s.jsonl" \
        --json --prompt "$(cat ../prompt)" </dev/null >../events 2>../err || rc=$?
    echo "$EPOCHREALTIME" > ../end
    echo "$rc" > ../rc
    echo "$task $v $rep $rc"
)
if [[ $1 == live ]]; then
    tasks=(bug reads chain)
    for rep in {1..5}; do
        for i in {0..3}; do
            pids=()
            for k in {0..2}; do
                run_one "${tasks[k]}" "${variants[(i+k+rep-1)%4]}" "$rep" &
                pids+=("$!")
            done
            for pid in "${pids[@]}"; do wait "$pid"; done
        done
    done
    exit
fi
check_tree() {
    diff -qr --no-dereference "$1/expected" "$1/work" >/dev/null
}
if [[ $1 == test ]]; then
    for task in bug reads chain; do (
        dir=$(mktemp -d "$base/test.XXXXXX")
        fixture "$task" "$dir"
        if check_tree "$dir" || sha256sum -c checksums >/dev/null 2>&1; then exit 1; fi
        cp ../expected/* .
        check_tree "$dir"
        sha256sum -c checksums >/dev/null
        touch stray
        if check_tree "$dir"; then exit 1; fi
        echo "$task: rejected pristine and stray; accepted expected"
    ); done
    exit
fi
if [[ $1 == medians ]]; then
    # Input is the sanitized report, not a session directory.
    jq -Rrs '
      def med($i): map(.[$i]|select(.!="NA")|tonumber) | sort |
        if length==0 then "NA" else (.[length/2|floor]+.[(length-1)/2|floor])/2 end;
      split("\n")[1:] | map(select(length>0)|split("\t")) |
      group_by(.[0:2])[] | [.[0][0],.[0][1],(map(select(.[3]=="true"))|length),
        med(4),med(5),med(6),med(7),med(14),med(15),
        (map(.[12]|tonumber)|add)] | @tsv'
    exit
fi
[[ $1 == report ]] || exit 2
# Match trace timestamps by record, never print the raw exchanges or commands.
row() (
    cd "$base/$1-$2-$3"
    local ok=false
    if [[ $(cat rc) == 0 ]] && check_tree . && jq -se 'last.reason=="stop"' events >/dev/null; then ok=true; fi
    awk '/write\([0-9]+<.*\/s.jsonl.audit.jsonl>,/ {print $1}' trace > times
    [[ -e s.jsonl.audit.jsonl ]] || : > s.jsonl.audit.jsonl
    jq -rs --arg task "$1" --arg v "$2" --argjson rep "$3" --argjson tree "$ok" \
        --argjson start "$(cat start)" --argjson end "$(cat end)" --slurpfile t times '
    def ms: . * 1000 | round;
    def verify: .name=="bash" and .args.command=="sha256sum -c checksums";
    def lookup: (.name=="read" or .name=="grep" or .name=="glob" or
       (.name=="bash" and (.args.command|test("\\b(cat|head|tail|less|more|sed|awk|rg|grep|find|ls|wc|nl|cut|sort|uniq|diff|stat)\\b"))));
    if length!=($t|length) then error("audit/trace mismatch") else . end |
    [.[]|select(.kind=="model_call")|.response|split("\n")[]|
        select(startswith("data: "))|.[6:]|fromjson?|select(.type=="response.completed")|
        .response|(.model+":"+.reasoning.effort)] as $settings |
    . as $log |
    reduce keys[] as $i ({n:0, tools:[], counts:[], model:[]};
        $log[$i] as $e |
        if $e.kind=="model_call" then
            .model += [($t[$i] - (if $i==0 then $start else $t[$i-1] end))] |
            .counts += [0] | .n+=1
        elif $e.kind=="tool_call" then
            $log[$i+1] as $r |
            .counts[-1]+=1 | .tools += [{name:$e.name,args:($e.args|fromjson),n:.n,
            time:($t[$i]-$start), duration:($t[$i+1]-$t[$i]),result:$r.captured,ok:($r.status=="ok")}]
        else . end) |
    [.tools[]|select(.name=="edit" and .ok)] as $edits |
    ([.tools[]|select(verify and .ok and (.result|startswith("exit 0\n")))] | last) as $check |
    [.tools[]|select(lookup and .ok)] as $reads |
    # Require evidence from an earlier reply, not guesses in the same batch.
    def evidence($path; $text):
        ((.args.path//.args.command//"")|contains($path)) and (.result|contains($text));
    def retrieved:
        if $task=="chain" then
            any($reads[]; evidence("blue.release"; "profile=west.conf") and
                (.n as $release |
                 any($reads[]; .n<$release and evidence("ACTIVE"; "blue.release")) and
                 any($reads[]; .n>$release and .n<$edits[0].n and evidence("west.conf"; "retries=2"))))
        else all($edits[]; . as $edit | any($reads[];
            .n<$edit.n and evidence(($edit.args.path|ltrimstr("./")); $edit.args.old_string))) end;
    {task:$task,variant:$v,rep:$rep,
     pass:($tree and ($edits|length)>0 and $check.time>$edits[-1].time and retrieved),
     first_ms:($edits[0].time|if . then ms else "NA" end),first_round:($edits[0].n//"NA"),
     wall_ms:(($end-$start)|ms),rounds:.n,calls:(.counts|map(tostring)|join(":")),
     reads:($reads|length),shell:([$reads[]|select(.name=="bash")]|length),
     repeats:(($reads|length)-($reads|unique_by([.name,.args,.result])|length)),
     batches:($reads|group_by(.n)|map(select(length>1))|length),
     after:(if $check then .n-$check.n else "NA" end),
     tool_ms:([.tools[].duration]|add//0|ms),model_gap_ms:(.model|add//0|ms),
     longest_gap_ms:(.model|max//0|ms),
     provider:(if ($settings|length)==.n and .n>0 then ($settings|unique|join(",")) else "NA" end)} | [.[]] | @tsv
    ' s.jsonl.audit.jsonl
)
printf 'task\tvariant\trep\tpass\tfirst_ms\tfirst_round\twall_ms\trounds\tcalls\treads\tshell\trepeats\tbatches\tafter\ttool_ms\tmodel_gap_ms\tlongest_gap_ms\tprovider\n'
for task in bug reads chain; do
    for v in "${variants[@]}"; do
        for rep in {1..5}; do row "$task" "$v" "$rep"; done
    done
done
