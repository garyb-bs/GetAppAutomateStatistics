# GetAppAutomateStatistics

This shell script grabs all of the App Automate session data for your account.

A few notes to help here:
 - It takes 3 parameters in; username, access key and project name. Each parameter must follow the filename when running in a terminal, and each must be enclosed in double quotes ""
 - If the project name parameter is omitted, the script defaults to retrieving data for all your projects.
 - On lines 23 and 24 of the script, I have specified a limit for the number of projects and builds to search. Feel free to change this.
 - If you retrieve data for all projects, it will take considerable time depending on the number of projects and builds you have. It might be quick now, but the execution time will increase as more projects are created over time.

