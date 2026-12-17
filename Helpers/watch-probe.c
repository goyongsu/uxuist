/* Read-only paired-device count via libimobiledevice. No UDIDs printed. */
#include <stdio.h>
#include <unistd.h>
#include <libimobiledevice/libimobiledevice.h>
#include <libimobiledevice/companion_proxy.h>
#include <plist/plist.h>

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    alarm(30);
    idevice_t device = NULL;
    companion_proxy_client_t client = NULL;
    plist_t registry = NULL;
    int rc = 1;
    int status = idevice_new_with_options(&device, argv[1], IDEVICE_LOOKUP_USBMUX);
    if (status != IDEVICE_E_SUCCESS) { fprintf(stderr, "device: %d\n", status); goto done; }
    status = companion_proxy_client_start_service(device, &client, "uxuist");
    if (status != COMPANION_PROXY_E_SUCCESS) { fprintf(stderr, "service: %d\n", status); goto done; }
    status = companion_proxy_get_device_registry(client, &registry);
    if (status == COMPANION_PROXY_E_NO_DEVICES) { puts("0"); rc = 0; goto done; }
    if (status != COMPANION_PROXY_E_SUCCESS) { fprintf(stderr, "registry: %d\n", status); goto done; }
    if (!registry || plist_get_node_type(registry) != PLIST_ARRAY) { fputs("format: 1\n", stderr); goto done; }
    printf("%u\n", (unsigned)plist_array_get_size(registry));
    rc = 0;
done:
    if (registry) plist_free(registry);
    if (client) companion_proxy_client_free(client);
    if (device) idevice_free(device);
    return rc;
}
