# dig without the debugging details: only the answer lines.
function dns -d "Look up the DNS records of a domain"
  if test (count $argv) -eq 0
    echo "Usage: dns domain [type]   (for example: dns github.com MX)" >&2
    return 1
  end
  if not command -q dig
    echo "dns: dig is not installed" >&2
    return 1
  end

  set -l answer (dig +noall +answer $argv)
  or begin
    # dig prints its own errors, such as an unreachable server, to stdout.
    printf '%s\n' $answer >&2
    return 1
  end
  if test (count $answer) -eq 0
    echo "dns: no records found for $argv" >&2
    return 1
  end
  printf '%s\n' $answer
end
