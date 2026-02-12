#!/bin/bash

sudo apt update
sudo apt install -y qemu-guest-agent
sudo service qemu-guest-agent start
