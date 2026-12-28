QT = Qt6Gui Qt6Qml Qt6Network
TOOLS := $(shell pkg-config --variable=libexecdir Qt6Core)
FLAGS := $(shell pkg-config --cflags $(QT))
LIBS := $(shell pkg-config --libs $(QT))

all: build/redarch-greeter
build:
	mkdir -p build
build/main.moc: main.cpp secret.h | build
	$(TOOLS)/moc $(FLAGS) $< -o $@
build/qrc.cpp: assets.qrc Main.qml | build
	$(TOOLS)/rcc $< -o $@
build/redarch-greeter: secret.h main.cpp build/main.moc build/qrc.cpp
	$(CXX) $(CPPFLAGS) $(CXXFLAGS) -O2 -Wall -Wextra -std=c++17 -fPIC -Ibuild $(FLAGS) main.cpp build/qrc.cpp $(LDFLAGS) $(LIBS) -o $@
preview: all
	./build/redarch-greeter --preview
clean:
	rm -rf build
.PHONY: all preview clean
