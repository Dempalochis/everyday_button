@{
    Name = 'focus'
    Planning = @{ IncludeMeetings = $false }
    Steps = @{
        Outlook = $false
        Firefox = $false
        Docker = $false
        Ollama = $false
        Dashboard = $false
        Meetings = $false
        Maintenance = $false
        Layout = $false
    }
    Layout = @{
        Slots = @(
            @{ App = 'Tasks'; ProcessNames = @('notepad++'); Column = 0; Columns = 2; Row = 0; Rows = 1 }
            @{ App = 'PyCharm'; ProcessNames = @('pycharm64', 'pycharm'); Column = 1; Columns = 2; Row = 0; Rows = 1 }
        )
    }
}
