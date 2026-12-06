# The visualizations import their libraries (D3, ...) from node_modules, which
# Hugo's js.Build bundles, so every target installs them first. `npm ci` runs
# only when package-lock.json is newer than the last install.
node_modules : package.json package-lock.json
	@echo "Installing the visualizations' JavaScript libraries ..."
	npm ci --no-audit --no-fund
	@touch node_modules

preview : node_modules
	@echo "Serving the preview site ..."
	hugo serve --buildDrafts --buildFuture --disableFastRender --port=54321

build : node_modules
	@echo "\nBuilding the website ..."
	hugo --cleanDestinationDir --minify
	@echo "Website finished building."

deploy : build
	@echo "\nDeploying the website ..."
	rsync --delete --omit-dir-times \
	  --exclude '.DS_Store' \
	  --exclude '.well-known' \
	  --exclude 'cgi-bin/' \
		--checksum -avz \
		--itemize-changes \
		public/ reclaim:~/legalmodernism.org/ | egrep -v '^\.'

.PHONY : preview build deploy
