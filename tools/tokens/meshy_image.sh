#!/bin/bash
# The tokens' one Meshy picture (tokens on a tray), then its download. Runs
# the paid stage once (skipped when its submit file is there). No URLs printed.
cd "$(dirname "$0")" || exit 1
W=$PWD/meshy
export NO_COLOR=1
M="npm exec --yes --package=meshy-cli@0.4.0 -- meshy"
F="--output-schema v1 --format json --no-update-check"
get() { python3 -I -c '
import json,sys
def find(o,k):
    if isinstance(o,dict):
        if o.get(k): return o[k]
        o=list(o.values())
    if isinstance(o,list):
        for v in o:
            r=find(v,k)
            if r: return r
print(find(json.load(open(sys.argv[1])),sys.argv[2]) or "")' "$1" "$2"; }
stage=$1
if [ "$stage" = image ]; then type=text-to-image; kind=image; else type=image-to-3d; kind=model; fi
if [ ! -s "$W/${stage}_submit.json" ]; then
  if [ "$stage" = image ]; then
    $M text-to-image create --ai-model nano-banana-pro --aspect-ratio 4:3 --async --operation-id tokens-image-1 $F --workspace "$W" \
      --prompt "$(python3 -c "import json;print(json.load(open('prompts.json'))['image_prompt'])")" > "$W/image_submit.json" 2> "$W/image_submit.err"
  else
    $M image-to-3d create --input-task-id "$(get "$W/image_submit.json" task_id)" --model-type smart-topology --target-polycount 15000 \
      --should-texture true --enable-pbr true --texture-resolution 4k --target-formats glb --async --operation-id tokens-model-1 $F --workspace "$W" \
      --texture-prompt "$(python3 -c "import json;print(json.load(open('prompts.json'))['model_texture_prompt'])")" > "$W/model_submit.json" 2> "$W/model_submit.err"
  fi
  echo "$stage submitted rc=$?"
fi
id=$(get "$W/${stage}_submit.json" task_id)
[ -z "$id" ] && { echo "$stage: no task id"; exit 1; }
[ -s "$W/${stage}_project.json" ] || $M project init --root "$W" --name "tokens-$stage" --task-id "$id" --task-type $type $F > "$W/${stage}_project.json" 2>/dev/null
pd=$(get "$W/${stage}_project.json" project_dir)
$M $type wait "$id" --timeout 1500 --project "$pd" $F > "$W/${stage}_wait.json" 2> "$W/${stage}_wait.err"
echo "$stage $(get "$W/${stage}_wait.json" status)"
tj=$(ls "$pd"/task_*.json | head -n 1)
if [ "$stage" = image ]; then
  $M download --task-json "$tj" --kind image --output-dir "$W/image" --overwrite $F > "$W/image_dl.json" 2>/dev/null
else
  $M download --task-json "$tj" --asset model.glb --output-dir "$W/model" --overwrite $F > "$W/model_dl.json" 2>/dev/null
fi
ls "$W/$stage"
