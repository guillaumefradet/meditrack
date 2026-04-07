
#Locals
locals {
  component_name = "${var.project_name}-${random_string.random.result}"
    mime_types = {
    html  = "text/html"
    css   = "text/css"
    js    = "application/javascript"
    jpg   = "image/jpeg"
    svg   = "image/svg+xml"
    eot   = "application/vnd.ms-fontobject"
    ttf   = "font/ttf"
    txt   = "text/plain"
    woff  = "font/woff"
    woff2 = "font/woff2"
    scss  = "text/x-scss"
  }
}

#Provider ramdom string
resource "random_string" "random" {
  special = false
  length  = 10
  upper   = false
}

##### RESEAU #####
#Création du VPC
resource "aws_vpc" "main" {
  cidr_block       = "10.0.0.0/16"
  instance_tenancy = "default"

  tags = {
    Name = "${local.component_name}-vpc"
  }
}
# Création du subnet
resource "aws_subnet" "main" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.1.0/24"
  map_public_ip_on_launch = true

  tags = {
    Name = "${local.component_name}-subnet"
  }
}
# Création du security groupe
resource "aws_security_group" "sg" {
  name        = "${local.component_name}-sg"
  description = "Autorise SSH, HTTPS et HTTP"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "SSH"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTPS"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${local.component_name}-sg"
  }
}

#Internet Gateway
resource "aws_internet_gateway" "gw" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${local.component_name}-gw"
  }
}
# Route Table

resource "aws_route_table" "rt" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.gw.id
  }

  tags = {
    Name = "${local.component_name}-rt"
  }
}

resource "aws_route_table_association" "a" {
  subnet_id      = aws_subnet.main.id
  route_table_id = aws_route_table.rt.id
}

##### STOCKAGE #####
//Création du bucket S3
resource "aws_s3_bucket" "website_bucket" {
  bucket = "s3-${local.component_name}"

  force_destroy = true
}

resource "aws_s3_bucket_website_configuration" "website_bucket_website" {
  bucket = aws_s3_bucket.website_bucket.id

  index_document {
    suffix = "index.html"
  }
  depends_on = [aws_s3_bucket_public_access_block.website_bucket_block]
}

#Ici c'est la qu'on définit qu'on block les requête public sur le bucket
resource "aws_s3_bucket_public_access_block" "website_bucket_block" {
  bucket = aws_s3_bucket.website_bucket.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

##### CloudFront #####
# OAI permettant à CloudFront d'accédé a notre bucket 
resource "aws_cloudfront_origin_access_identity" "oai" {
  comment = "OAI for MediTrack Bucket"
}

# Policy autorisant uniquement Cloudfront à lire les fichiers du bucket
data "aws_iam_policy_document" "s3_policy" {
  statement {
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.website_bucket.arn}/*"]

    principals {
      type        = "AWS"
      identifiers = [aws_cloudfront_origin_access_identity.oai.iam_arn]
    }
  }
}

# Attachement de la policy a notre bucket
resource "aws_s3_bucket_policy" "static_website_bucket_policy" {
  depends_on = [aws_s3_bucket.website_bucket, aws_s3_bucket_website_configuration.website_bucket_website]
  bucket     = aws_s3_bucket.website_bucket.id
  policy     = data.aws_iam_policy_document.s3_policy.json
}

# Config de la distribution CloudFront
resource "aws_cloudfront_distribution" "cdn" {
  origin {
    domain_name = aws_s3_bucket.website_bucket.bucket_regional_domain_name
    origin_id   = aws_s3_bucket.website_bucket.id

    s3_origin_config {
      origin_access_identity = aws_cloudfront_origin_access_identity.oai.cloudfront_access_identity_path
    }
  }

  enabled             = true
  is_ipv6_enabled     = true
  default_root_object = "index.html"

  default_cache_behavior {
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    target_origin_id       = aws_s3_bucket.website_bucket.id
    viewer_protocol_policy = "redirect-to-https"

    forwarded_values {
      query_string = false
      cookies { forward = "none" }
    }

    min_ttl     = 0
    default_ttl = 3600
    max_ttl     = 86400
  }

  price_class = "PriceClass_100"

  viewer_certificate {
    cloudfront_default_certificate = true
  }

  restrictions {
    geo_restriction { restriction_type = "none" }
  }

  tags = { Name = "${local.component_name}-cdn" }
}


# Copie de tout le site meditrack dans notre bucket 
resource "aws_s3_object" "website" {
  bucket       = aws_s3_bucket.website_bucket.id
  for_each = fileset("../../site/", "**/*.*")

  key    = each.value
  source = "../../site/${each.value}"

  etag   = filemd5("../../site/${each.value}")
  content_type = lookup(tomap(local.mime_types), element(split(".", each.value), length(split(".", each.value)) - 1), "application/octet-stream")
}

##### INSTANCE #####
#Chiffrement ebs sur l'ensemble de nos volumes
resource "aws_ebs_encryption_by_default" "enabled" {
  enabled = true
}
#Clef ssh pour connexion Ansible
resource "aws_key_pair" "meditrack" {
  key_name   = "${local.component_name}-key"
  public_key = file("~/.ssh/id_rsa.pub")
}
#Création de l'EC2
data "aws_ami" "ubuntu" {
  most_recent = true

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }

  owners = ["099720109477"] # Canonical
}

resource "aws_instance" "web" {
  ami             = data.aws_ami.ubuntu.id
  instance_type   = "t2.micro"
  subnet_id       = aws_subnet.main.id
  security_groups = ["${aws_security_group.sg.id}"]
  key_name        = aws_key_pair.meditrack.key_name
  tags = {
    Name = "${local.component_name}-ec2"
  }
}

