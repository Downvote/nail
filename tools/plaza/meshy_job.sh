#!/bin/bash
# One Meshy plaza prop: submit (once), wait, download its GLB and thumbnail
# into tools/plaza/meshy/<id>/ (gitignored: the task records hold signed
# URLs). Arg: a prop id from tools/plaza/meshy_prompts.json. Prints no URLs.
# A STOP file in the workspace (written on exit 9, no credit) stops new
# submissions.
id="$1"
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
W="$ROOT/tools/plaza/meshy"
P="$ROOT/tools/plaza/meshy_prompts.json"
M="npm exec --yes --package=meshy-cli@0.4.0 -- meshy"
F="--output-schema v1 --format json --no-update-check"
mkdir -p "$W"
log() { echo "$(date +%T) $id $*" | grep -v https >> "$W/run.log"; }
val() { # one value (task_id, project_dir or status) from a CLI result
  python3 -I -c '
import json, sys
d = json.load(open(sys.argv[1])); r = d.get("result") or {}; k = sys.argv[2]
if k == "task_id": v = r.get("task_id") or (r.get("submission") or {}).get("task_id")
elif k == "project_dir": v = r.get("project_dir")
else: v = (r.get("task") or {}).get("status")
if v and "http" not in str(v): print(v)' "$1" "$2" 2>/dev/null
}
cd "$W" || exit 1
[ -f "$W/$id/model.glb" ] && [ -f "$W/$id/thumbnail.png" ] && { log "done already"; exit 0; }
tid=$(val "$W/${id}_submit.json" task_id)
if [ -z "$tid" ]; then
  [ -f "$W/STOP" ] && { log "stopped (no credit)"; exit 0; }
  prompt=$(python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d["_style"]+" "+d["props"][sys.argv[2]]["prompt"])' "$P" "$id")
  poly=$(python3 -I -c 'import json,sys; print(int(json.load(open(sys.argv[1]))["props"][sys.argv[2]]["polycount"]))' "$P" "$id")
  [ -z "$prompt" ] || [ -z "$poly" ] && { log "no prompt for $id"; exit 1; }
  data="{\"ai_model\":\"meshy-t2\",\"target_polycount\":$poly,\"should_texture\":true,\"texture_model\":\"meshy-7\",\"enable_pbr\":true,\"texture_resolution\":\"2k\",\"target_formats\":[\"glb\"]}"
  $M text-to-3d create --prompt "$prompt" --data "$data" \
    --async --operation-id "plaza-$id-1" $F --workspace "$W" > "$W/${id}_submit.json" 2> "$W/${id}_submit.err"
  rc=$?
  if [ $rc -eq 9 ]; then touch "$W/STOP"; log "exit 9: insufficient credit, stopping"; exit 9; fi
  tid=$(val "$W/${id}_submit.json" task_id)
  [ -z "$tid" ] && { log "submit failed rc=$rc"; exit 1; }
  log "submitted"
fi
pd=$(val "$W/${id}_project.json" project_dir)
if [ -z "$pd" ]; then
  $M project init --root "$W" --name "plaza-$id" --task-id "$tid" --task-type text-to-3d $F > "$W/${id}_project.json" 2>/dev/null
  pd=$(val "$W/${id}_project.json" project_dir)
  [ -z "$pd" ] && { log "project init failed"; exit 1; }
fi
for try in 1 2 3; do
  $M text-to-3d wait "$tid" --timeout 560 --project "$pd" --stage generate $F > "$W/${id}_wait.json" 2> "$W/${id}_wait.err"
  st=$(val "$W/${id}_wait.json" status)
  [ "$st" = "SUCCEEDED" ] && break
  { [ "$st" = "FAILED" ] || [ "$st" = "CANCELED" ]; } && { log "task $st"; exit 1; }
  log "wait try $try: ${st:-no status}"
done
[ "$st" = "SUCCEEDED" ] || { log "not finished"; exit 1; }
mkdir -p "$W/$id"
for a in model.glb thumbnail.primary; do
  out="$W/$id/$a"; [ "$a" = thumbnail.primary ] && out="$W/$id/thumbnail.png"
  $M download --task-json "$pd/task_$tid.json" --asset "$a" --output "$out" --project "$pd" --stage delivered $F > "$W/${id}_dl_$a.json" 2>/dev/null
done
[ -f "$W/$id/model.glb" ] && log "downloaded $(stat -c %s "$W/$id/model.glb") bytes" || log "download failed"
