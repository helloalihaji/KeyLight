BINARY = kb-light
INSTALL_BIN = $(HOME)/.local/bin/$(BINARY)
PLIST_NAME = com.alirezahaji.kb-light.plist
LAUNCH_AGENT = $(HOME)/Library/LaunchAgents/$(PLIST_NAME)

all: $(BINARY)

$(BINARY): kb-light.m
	clang -O2 -framework Cocoa -framework Carbon kb-light.m -o $(BINARY)

install: $(BINARY)
	mkdir -p $(HOME)/.local/bin $(HOME)/.local/share/kb-light
	cp $(BINARY) $(INSTALL_BIN)
	cp kb-light.m $(HOME)/.local/share/kb-light/kb-light.m
	sed "s|__HOME__|$(HOME)|g" $(PLIST_NAME) > $(LAUNCH_AGENT)
	-launchctl bootout gui/$$(id -u)/com.alirezahaji.kb-light 2>/dev/null
	launchctl bootstrap gui/$$(id -u) $(LAUNCH_AGENT)

uninstall:
	-launchctl bootout gui/$$(id -u)/com.alirezahaji.kb-light 2>/dev/null
	rm -f $(LAUNCH_AGENT) $(INSTALL_BIN)

clean:
	rm -f $(BINARY)
