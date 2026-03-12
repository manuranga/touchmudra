CC = clang
CFLAGS = -Wall -O2
FRAMEWORKS = -framework Foundation -framework Cocoa -framework CoreGraphics
DIST = dist

all: $(DIST)/gesture-capture $(DIST)/gesture-capture-classify $(DIST)/gesture-capture-classify-send $(DIST)/gesture-classify

$(DIST):
	mkdir -p $(DIST)

$(DIST)/gesture-capture: gesture-capture.m gesture-jsonl.h gesture-mt-load.h gesture-mt-types.h | $(DIST)
	$(CC) $(CFLAGS) $(FRAMEWORKS) -o $@ $<

$(DIST)/gesture-capture-classify: gesture-capture-classify.m gesture-detector.h gesture-common.h gesture-mt-load.h gesture-mt-types.h | $(DIST)
	$(CC) $(CFLAGS) $(FRAMEWORKS) -o $@ $<

$(DIST)/gesture-capture-classify-send: gesture-capture-classify-send.m gesture-detector.h gesture-common.h gesture-mt-load.h gesture-mt-types.h | $(DIST)
	$(CC) $(CFLAGS) $(FRAMEWORKS) -o $@ $<

$(DIST)/gesture-classify: gesture-classify.m gesture-common.h gesture-jsonl.h gesture-mt-types.h | $(DIST)
	$(CC) $(CFLAGS) $(FRAMEWORKS) -o $@ $<

test: $(DIST)/gesture-classify
	node test.js

clean:
	rm -rf $(DIST)

.PHONY: all clean test
