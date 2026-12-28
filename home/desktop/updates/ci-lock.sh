# The lock the CI tried (.github/workflows/updates.yml) over ours: its inputs,
# except those on hold and those we already have newer (chix, right after a
# push), which stay as they are here
#   ci_lock CI_LOCK OUR_LOCK HOLD
ci_lock() {
  jq --slurpfile ours "$2" --arg hold " $3 " '
    . as $ci | $ours[0] as $o
    | reduce ($o.nodes.root.inputs | to_entries[] | select(.value | type == "string")) as $i (.;
        $ci.nodes.root.inputs[$i.key] as $n
        | if ($n | type) != "string" then .
          else $o.nodes[$i.value] as $old
            | if ($hold | contains(" \($i.key) "))
                or (($old.locked.lastModified // 0) > ($ci.nodes[$n].locked.lastModified // 0))
              then .nodes[$n].locked = $old.locked | .nodes[$n].original = $old.original
              else . end
          end)' "$1"
}
