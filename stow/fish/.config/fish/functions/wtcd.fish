# Change into a worktree directory under WT_DIR or the inferred repo worktree root.
function wtcd -d "Change into a Git worktree directory"
  set -l usage "Usage: wtcd directory"
  argparse 'h/help' -- $argv
  or return 1

  if set -q _flag_help
    echo $usage
    return 0
  end

  set -l directory $argv[1]
  if test (count $argv) -ne 1; or test -z "$directory"
    echo $usage >&2
    return 1
  end

  set -l worktree_dir (__wt.dir)
  or return 1

  if string match -q '/*' -- "$directory"
    cd "$directory"
  else
    cd "$worktree_dir/$directory"
  end
end
