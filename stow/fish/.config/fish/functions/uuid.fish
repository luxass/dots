# uuidgen prints capitals on macOS, and minimal Linux systems do not have it.
function uuid -d "Print a random lowercase UUID"
  if command -q uuidgen
    # Not `string lower`: it fails when the text is lowercase already, as on Linux.
    uuidgen | tr A-F a-f
  else
    cat /proc/sys/kernel/random/uuid
  end
end
