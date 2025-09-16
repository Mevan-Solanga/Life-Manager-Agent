@echo off
REM Run linters if/when configured
pushd services\web
if exist package.json (npm run lint) else (echo web: no package.json)
popd
pushd services\api
if exist package.json (npm run lint) else (echo api: no package.json)
popd
echo Lint done.
