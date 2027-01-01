# A ULID is 10 characters of time in milliseconds, then 16 random ones, in Crockford's
# Base32, so IDs sort by creation time. IDs from the same millisecond have no set order.
# Perl, because Fish has no millisecond clock on macOS. It comes with macOS and Git.
function ulid -d "Print a ULID, a unique ID that sorts by creation time"
  perl -MTime::HiRes=time -e '
    my @alphabet = split //, "0123456789ABCDEFGHJKMNPQRSTVWXYZ";
    open(my $random, "<:raw", "/dev/urandom") or die "ulid: $!\n";
    read($random, my $bytes, 16) == 16 or die "ulid: no random data\n";
    my $now = int(time * 1000);
    my @time = map { $alphabet[($now >> (45 - 5 * $_)) & 31] } 0 .. 9;
    my @random = map { $alphabet[ord($_) & 31] } split //, $bytes;
    print @time, @random, "\n";
  '
end
