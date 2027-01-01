function scratch -d "Open a new temporary file in the editor"
  set -l file (mktemp)
  or return 1
  # EDITOR can hold arguments, such as "code --wait".
  set -l editor (string split -n ' ' -- "$EDITOR")
  set -q editor[1]
  or set editor nvim
  # Print the path, so the file can be found again.
  echo $file
  $editor $file
end
