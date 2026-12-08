@{
            Index = @'
100644 4899abe4800ef96bebf2aae58741faa27ece3f0a 1	crates/larp-formats/src/bcpack.rs
100644 74f2a0bb289b0ca8bc1e6413fafb0d2045c5a415 2	crates/larp-formats/src/bcpack.rs
100644 d6a268e7ee2eee6909b8c4b62fcbfa63404fabbc 3	crates/larp-formats/src/bcpack.rs
'@
            Reason = 'Use the strip decoder, which supersedes the upstream whole-output BCPack scratch buffer.'
            UseIncoming = $true
        }
