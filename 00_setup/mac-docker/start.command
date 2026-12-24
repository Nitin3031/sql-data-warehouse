#!/bin/zsh
set -eu
cd "${0:A:h}"
command -v docker >/dev/null || { print "Install Docker Desktop first."; exit 1; }
print "Local development with SQL Server 2022. Review the Microsoft license before continuing."
print "https://www.microsoft.com/en-us/useterms"
read "consent?Do you accept the SQL Server license for this container? Type YES to proceed: "
[[ "$consent" == YES ]] || exit 1
export ACCEPT_EULA=Y
read -rs "MSSQL_SA_PASSWORD?Enter your private local SQL Server password (reuse it for an existing volume): "
print
export MSSQL_SA_PASSWORD
docker compose up -d
unset MSSQL_SA_PASSWORD
print "When SQL Server is ready, connect to localhost,14338. The mounted data folder is /input."
print "Follow the setup guide to run the SQL scripts."
