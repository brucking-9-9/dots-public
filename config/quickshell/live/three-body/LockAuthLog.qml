// Tells the launcher (lock/three-body-lockscreen.sh) when a password is being checked, by two log lines:
//   "THREE-BODY-LOCK checking"            PAM has the password (LockContext `auth` became "checking")
//   "THREE-BODY-LOCK check over (<auth>)" the check ended without a grant (denied, error)
// From "checking" until "check over" (or until "granted", which LockContext logs itself) the lock may be about
// to open, so a lock request does not count it as a lock: it ends it and locks again (the attempt in flight is
// lost). Reads LockContext, changes nothing in it. Used by lock.qml and lock-standby.qml.
import QtQuick

QtObject {
    property var context: null
    readonly property string auth: context ? context.auth : ""
    property bool checking: false
    onAuthChanged: {
        if (auth === "checking") {
            if (!checking) { checking = true; console.log("THREE-BODY-LOCK checking"); }
        } else if (checking) {
            checking = false;
            // a grant sets `granted` before it clears `auth`, and logs "granted" itself right after
            if (!context || !context.granted) console.log("THREE-BODY-LOCK check over (" + auth + ")");
        }
    }
}
