CXX := clang++
CXXFLAGS := -std=c++20 -O2 -Wall -Wextra -Wpedantic -mmacosx-version-min=14.0 -ISources/PulseCore
OBJCFLAGS := -fobjc-arc
FRAMEWORKS := -framework AppKit -framework Foundation -framework IOKit -framework ServiceManagement
APP := Pulse.app
BIN := $(APP)/Contents/MacOS/Pulse
OBJECTS := .build/ResourceSampler.o .build/SystemSampler.o .build/Dashboard.o .build/Preferences.o .build/main.o

.PHONY: all run test
all: $(BIN)

$(BIN): $(OBJECTS) Resources/Info.plist Resources/Pulse.icns Resources/Pulse.png
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp Resources/Info.plist $(APP)/Contents/
	cp Resources/Pulse.icns Resources/Pulse.png $(APP)/Contents/Resources/
	$(CXX) $(CXXFLAGS) $(OBJECTS) $(FRAMEWORKS) -o $@
	codesign --force --sign - --timestamp=none $(APP)
	codesign --verify --strict $(APP)

.build:
	mkdir -p $@

.build/%.o: Sources/PulseCore/%.cpp | .build
	$(CXX) $(CXXFLAGS) -MMD -MP -c $< -o $@

.build/%.o: Sources/PulseCore/%.mm | .build
	$(CXX) $(CXXFLAGS) $(OBJCFLAGS) -MMD -MP -c $< -o $@

.build/%.o: Sources/Pulse/%.mm | .build
	$(CXX) $(CXXFLAGS) $(OBJCFLAGS) -MMD -MP -c $< -o $@

-include $(OBJECTS:.o=.d)

.build/ResourceSamplerTests: Tests/ResourceSamplerTests.cpp .build/ResourceSampler.o
	$(CXX) $(CXXFLAGS) $^ -o $@

.build/SystemSamplerTests: Tests/SystemSamplerTests.mm .build/SystemSampler.o
	$(CXX) $(CXXFLAGS) $(OBJCFLAGS) $^ -framework Foundation -framework IOKit -o $@

.build/HistoryTests: Tests/HistoryTests.cpp Sources/PulseCore/History.hpp | .build
	$(CXX) $(CXXFLAGS) $< -o $@

test: .build/ResourceSamplerTests .build/SystemSamplerTests .build/HistoryTests
	.build/ResourceSamplerTests
	.build/SystemSamplerTests
	.build/HistoryTests

run: all
	open $(APP)

.PHONY: test-ui
.build/DashboardTests: Tests/DashboardTests.mm .build/Dashboard.o Resources/Pulse.png
	cp Resources/Pulse.png .build/
	$(CXX) $(CXXFLAGS) $(OBJCFLAGS) -ISources/Pulse $< .build/Dashboard.o -framework AppKit -o $@

test-ui: .build/DashboardTests
	.build/DashboardTests
