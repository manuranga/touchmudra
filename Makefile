CC = clang
CFLAGS = -Wall -O2
FRAMEWORKS = -framework Foundation -framework Cocoa -framework CoreGraphics
DIST = dist

all: $(DIST)/tm-capture $(DIST)/tm-capture-classify $(DIST)/touchmudra $(DIST)/tm-classify

$(DIST):
	mkdir -p $(DIST)

$(DIST)/tm-capture: tm-capture.m tm-jsonl.h tm-mt-load.h tm-mt-types.h | $(DIST)
	$(CC) $(CFLAGS) $(FRAMEWORKS) -o $@ $<

$(DIST)/tm-capture-classify: tm-capture-classify.m tm-runtime.h tm-engine.h tm-mt-load.h tm-mt-types.h | $(DIST)
	$(CC) $(CFLAGS) $(FRAMEWORKS) -o $@ $<

$(DIST)/touchmudra: touchmudra.m tm-runtime.h tm-engine.h tm-mt-load.h tm-mt-types.h | $(DIST)
	$(CC) $(CFLAGS) $(FRAMEWORKS) -o $@ $<

$(DIST)/tm-classify: tm-classify.m tm-engine.h tm-jsonl.h tm-mt-types.h | $(DIST)
	$(CC) $(CFLAGS) $(FRAMEWORKS) -o $@ $<

test: $(DIST)/tm-classify
	node test.js

clean:
	rm -rf $(DIST)

.PHONY: all clean test
