import Foundation

// Generated format coverage, independent of keyboard, Keychain and clipboard.
// Include both notice orders, CRLF wrapping, mixed case and leading zeros.
@main struct VerificationReplay {
    static func main() {
        let starters = [
            ("Your verification code is 012345","012345"),
            ("Your sign-in code is:\r\n\r\n00aB07","00aB07"),
            ("Use 012345 to sign in to Example","012345"),
            ("Use 012345 as your verification code","012345"),
            ("012345 is your OTP","012345"),
            ("Use 012345 to log in to Sample Mail","012345")
        ]
        let expiry = ["Expires in 1 minute","Valid for 10 minutes",
                      "It expires in 5 minutes","This code is valid for 4 minutes"]
        let warnings = ["Never share it","Don’t share this code with anyone","Do not share this code"]
        let separators = [". ",".\n","\r\n\r\n","\n"]
        let invalidTails = ["\n@example.test #012345"," 2277","\nOTP: 812434"," https://example.test"]
        var correct = 0, wrong = 0, invalid = 0
        var times = [UInt64]()
        func check(_ line:String, expected:String) {
            let start = DispatchTime.now().uptimeNanoseconds
            let pick = SharedCodeSelection.labeledCode(in:line)?.value
            times.append(DispatchTime.now().uptimeNanoseconds-start)
            if pick == expected { correct += 1 }
            else if pick != nil { wrong += 1 }
            for tail in invalidTails where SharedCodeSelection.labeledCode(in:line+tail) != nil {
                invalid += 1
            }
        }
        for (line,gold) in starters {
            for time in expiry {
                for warning in warnings {
                    for a in separators {
                        for b in separators {
                            check(line+a+time+b+warning,expected:gold)
                            check(line+a+warning+b+time,expected:gold)
                        }
                    }
                }
            }
        }
        times.sort()
        print("Correct",correct,"of",times.count,"wrong value",wrong)
        print("Invalid accepted",invalid,"of",times.count*invalidTails.count)
        print("Positive p50 / p95 (ns)",times[times.count/2],times[times.count*95/100])
        precondition(wrong == 0 && invalid == 0)
        if CommandLine.arguments.contains("--require-all") { precondition(correct == times.count) }
    }
}
