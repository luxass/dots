function tempd -d "Create a temporary directory and change into it"
  set -l directory (mktemp -d)
  or return 1
  cd $directory
  and pwd
end
