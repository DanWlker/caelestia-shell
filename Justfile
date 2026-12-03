install:
    cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DENABLE_MODULES="extras;plugin"  -DCMAKE_INSTALL_PREFIX="$HOME/.local" -DCMAKE_INSTALL_LIBDIR=lib -DPKG_CONFIG_EXECUTABLE=/usr/bin/pkg-config
    cmake --build build --target version
    cmake --build build
    cmake --install build

# Restart the running shell the way Hyprland starts it (picks up a newly installed plugin)
restart:
    -qs kill -c caelestia
    timeout 5 sh -c 'while qs list -c caelestia 2>/dev/null | grep -q "Process ID"; do sleep 0.1; done' || { echo "The old shell is still running after 5s"; exit 1; }
    uwsm-app -s b -- qs -c caelestia -n -d > /dev/null 2>&1 # its log: qs log -c caelestia
