#!/bin/bash
du -sh /opt/mira/* /opt/mira/.[!.]* 2>/dev/null | sort -h | tail -15; find /opt/mira -maxdepth 1 -type f | head -20
