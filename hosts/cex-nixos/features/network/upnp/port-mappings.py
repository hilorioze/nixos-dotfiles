import socket
import sys

import miniupnpc


def main() -> None:
    router: miniupnpc.UPnP = miniupnpc.UPnP()
    router.discoverdelay = 2000

    router.discover()
    router.selectigd()

    for mapping in sys.argv[1:]:
        port, protocol = mapping.split("/")

        # settings writes on this router drop its nat state for the whole house; it also leaves the mappings out of its list, so ask for each one
        if router.getspecificportmapping(int(port), protocol) is None:
            router.addportmapping(int(port), protocol, router.lanaddr, int(port), socket.gethostname(), "")


if __name__ == "__main__":
    main()
