import QtQuick
import net.asivery.CommandExecutor 1.0

Item {
    function launch() {
        launcher.executeCommand("/home/root/.local/opt/remarkable-weread/bin/start-remarkable-weread.sh", [])
    }

    CommandExecutor {
        id: launcher
    }
}
