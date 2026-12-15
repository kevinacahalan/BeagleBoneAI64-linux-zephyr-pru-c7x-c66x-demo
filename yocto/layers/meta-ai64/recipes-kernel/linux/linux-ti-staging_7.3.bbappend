# Let the main-domain R5F cores restart after a stop and give pru_rproc
# the virtio kick and vring interrupt handler RTU0's RPMsg needs
# (see the patches).
FILESEXTRAPATHS:prepend := "${THISDIR}/files:"
SRC_URI += " \
    file://0001-remoteproc-k3-r5-keep-split-mode-cores-powered-on-stop.patch \
    file://0002-remoteproc-pru-add-virtio-kick-and-vring-interrupt.patch \
"
