CC = clang
CFLAGS = -Wall -O2
FRAMEWORKS = -framework Foundation -framework Cocoa -framework CoreGraphics
DIST = dist

all: $(DIST)/gesture-capture $(DIST)/gesture-capture-classify $(DIST)/gesture-capture-classify-send $(DIST)/gesture-classify

$(DIST):
	mkdir -p $(DIST)

$(DIST)/gesture-capture: gesture-capture.m gesture-jsonl.h gesture-mt-load.h gesture-mt-types.h | $(DIST)
	$(CC) $(CFLAGS) $(FRAMEWORKS) -o $@ $<

$(DIST)/gesture-capture-classify: gesture-capture-classify.m gesture-runtime.h gesture-engine.h gesture-mt-load.h gesture-mt-types.h | $(DIST)
	$(CC) $(CFLAGS) $(FRAMEWORKS) -o $@ $<

$(DIST)/gesture-capture-classify-send: gesture-capture-classify-send.m gesture-runtime.h gesture-engine.h gesture-mt-load.h gesture-mt-types.h | $(DIST)
	$(CC) $(CFLAGS) $(FRAMEWORKS) -o $@ $<

$(DIST)/gesture-classify: gesture-classify.m gesture-engine.h gesture-jsonl.h gesture-mt-types.h | $(DIST)
	$(CC) $(CFLAGS) $(FRAMEWORKS) -o $@ $<

test: $(DIST)/gesture-classify
	node test.js

clean:
	rm -rf $(DIST)

.PHONY: all clean test
