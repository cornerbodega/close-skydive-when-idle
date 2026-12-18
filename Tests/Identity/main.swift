import Foundation

precondition(!Identity.signedProcess(getpid()))
precondition(!Identity.signedProcess(0))
precondition(!Identity.signedBundle(URL(fileURLWithPath: "build/IdleReview.app")))
print("PASS unrelated process, invalid PID and ad hoc app cannot satisfy the Skydive signature rule")
