ARG FCOS_IMG=quay.io/fedora/fedora-coreos:stable
# podman run --rm -i --pull=always ${FCOS_IMG} sh -c '. /etc/os-release && echo $VERSION_ID'
ARG MAJOR_VER

FROM ${FCOS_IMG} AS fcos-query

RUN rpm -q kernel --queryformat '%{VERSION}-%{RELEASE}.%{ARCH}' > /kver.txt

FROM registry.fedoraproject.org/fedora:${MAJOR_VER} AS build
COPY --from=fcos-query /kver.txt /kver.txt
RUN set -eux; \
	# https://github.com/zfsonlinux/zfsonlinux.github.com/tree/master/fedora
	dnf install -y fedora-repos-archive https://zfsonlinux.org/fedora/zfs-release-3-2$(rpm --eval "%{dist}").noarch.rpm; \
	dnf install -y kernel-devel-$(cat /kver.txt) rpm-build; \
	dnf builddep -y zfs;
RUN set -eux; \
	dnf download -y --srpm --destdir /tmp zfs; \
	rpm -i -D '_topdir /tmp' /tmp/zfs*.rpm; \
	mkdir build; \
	tar -xf /tmp/SOURCES/zfs-*.tar.gz --strip-components 1 -C build
ARG BUILD_JOBS=''
RUN set -eux; \
	cd build; \
	./configure --with-config=kernel --with-linux{,-obj}=/usr/src/kernels/$(cat /kver.txt); \
	make -j ${BUILD_JOBS:-$(nproc)} rpm-utils rpm-kmod; \
	rm -fv *-devel-*.rpm *-debug*.rpm zfs-test-*.rpm *.src.rpm; \
	mkdir /rpms; \
	mv -v *.rpm /rpms/

FROM ${FCOS_IMG}

LABEL org.opencontainers.image.source=https://github.com/computator/fcos-zfs-image

COPY --from=build /rpms/*.rpm /tmp/
RUN --mount=type=tmpfs,destination=/run \
	set -eux; \
	dnf install --refresh -y /tmp/*.rpm; \
	depmod -a $(rpm -q kernel --queryformat '%{VERSION}-%{RELEASE}.%{ARCH}'); \
	echo zfs > /etc/modules-load.d/zfs.conf; \
	rm -rf /tmp/* /var/cache /var/lib/dnf /var/lib/pcp /var/log; \
	bootc container lint

COPY fcos-zfs-autoupdate.* /usr/lib/systemd/system/
RUN set -eux; \
	systemctl mask zincati; \
	systemctl enable fcos-zfs-autoupdate.timer; \
	bootc container lint
