# Amazon Linux 2023 minimal arm64 for new hosts, pinned so a release between
# plan and apply changes nothing; .github/workflows/bump-ami.yml bumps it
locals {
  amazon_linux_ami = "ami-01246aa054299777c"
}
