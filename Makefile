CC = clang
CFLAGS = -Wall -O2
FRAMEWORKS = -framework Foundation -framework Cocoa -framework CoreGraphics
DIST = dist

all: $(DIST)/gesture-log $(DIST)/gesture-detect $(DIST)/gesture-send $(DIST)/gesture-classify

$(DIST):
	mkdir -p $(DIST)

$(DIST)/gesture-log: gesture-log.m gesture-jsonl.h gesture-mt-load.h gesture-mt-types.h | $(DIST)
	$(CC) $(CFLAGS) $(FRAMEWORKS) -o $@ $<

$(DIST)/gesture-detect: gesture-detect.m gesture-detector.h gesture-common.h gesture-mt-load.h gesture-mt-types.h | $(DIST)
	$(CC) $(CFLAGS) $(FRAMEWORKS) -o $@ $<

$(DIST)/gesture-send: gesture-send.m gesture-detector.h gesture-common.h gesture-mt-load.h gesture-mt-types.h | $(DIST)
	$(CC) $(CFLAGS) $(FRAMEWORKS) -o $@ $<

$(DIST)/gesture-classify: gesture-classify.m gesture-common.h gesture-jsonl.h gesture-mt-types.h | $(DIST)
	$(CC) $(CFLAGS) $(FRAMEWORKS) -o $@ $<

test: $(DIST)/gesture-classify
	node test.js

clean:
	rm -rf $(DIST)

.PHONY: all clean test
