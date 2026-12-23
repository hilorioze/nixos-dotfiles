import socket
import sys
from concurrent.futures import Future, ThreadPoolExecutor

import miniupnpc


def main() -> None:
    router: miniupnpc.UPnP = miniupnpc.UPnP()
    router.discoverdelay = 2000

    router.discover()
    router.selectigd()

    def publish_port(mapping: str) -> None:
        port, protocol = mapping.split("/")

        # settings writes on this router drop its nat state for the whole house; it also leaves the mappings out of its list, so ask for each one
        if router.getspecificportmapping(int(port), protocol) is None:
            router.addportmapping(int(port), protocol, router.lanaddr, int(port), socket.gethostname(), "")

    # try every port before failing on a refused one
    with ThreadPoolExecutor(max_workers=1) as executor:
        results: list[Future[None]] = [executor.submit(publish_port, mapping) for mapping in sys.argv[1:]]

    for result in results:
        result.result()


if __name__ == "__main__":
    main()
