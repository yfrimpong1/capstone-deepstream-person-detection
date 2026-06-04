# Phase B — Launch & Run Checklist

> **Status:** Internal checklist. NOT a graded deliverable.
> **Cost note:** Sections 1 and 2 are free. Section 3 onward starts the paid GPU clock.

This is everything you need to do to take the project from "all files authored" to
"demo video produced." Work top-to-bottom; nothing here is GPU-billed until **§3.4**
(launching the instance).

---

## Section 1 — Get an NGC API key  *(free, ~5 min)*

NGC (NVIDIA GPU Cloud) is NVIDIA's free catalog. The key lets the `ngc` CLI and `docker`
pull PeopleNet and the DeepStream / Triton container images.

- [ ] **1.1** Go to <https://ngc.nvidia.com> and sign up (free, any email).
- [ ] **1.2** After login, top-right user menu → **Setup** → **Generate API Key**.
- [ ] **1.3** Click **Generate API Key**, confirm. **Copy the key now** — NGC will not
      show it again. Stash it in your password manager.
- [ ] **1.4** Note your **NGC org name** (shown on the same page, e.g. `0123456789ab`).
      You'll need it once during `ngc config set` on the instance.

That's it for §1. The key is used twice on the EC2 instance later: once for `ngc config
set`, once for `docker login nvcr.io`.

---

## Section 2 — Set up AWS to launch g4dn Spot  *(free until launch, 10–30 min)*

The big gotcha: **new AWS accounts have a default Spot GPU quota of 0**, so the launch
will silently fail until the quota is raised. Do this *before* the launch attempt.

### 2.1 Pick a region

g4dn is widely available; pick whichever is closest to you for SSH latency. Suggested:

- US East (N. Virginia) — `us-east-1`  ← cheapest g4dn pricing on average
- US West (Oregon) — `us-west-2`
- EU (Ireland) — `eu-west-1`

- [ ] **2.1** Switch the AWS console region selector (top-right) to your chosen region.
      **Stick to this region** for every subsequent step.

### 2.2 Request the Spot GPU quota (if you don't have it)

g4dn.xlarge has **4 vCPUs**. You need at least 4 vCPUs of the
*"All G and VT Spot Instance Requests"* quota.

- [ ] **2.2.1** AWS Console → **Service Quotas** → **AWS services** → **Amazon EC2**.
- [ ] **2.2.2** Search for **"All G and VT Spot Instance Requests"**.
- [ ] **2.2.3** If "Applied quota value" is `0`, click **Request quota increase** and
      ask for **4** (or 8 if you want headroom). Justification: *"Running a single
      g4dn.xlarge for a short-duration ML capstone project."* Approval is usually
      same-day; sometimes minutes.
- [ ] **2.2.4** Wait for the approval email before continuing.

> If you already have on-demand g4dn quota (most accounts do), you can fall back to
> on-demand for the demo — it's ~3× the cost but still only a few dollars for a short
> run. The README also notes this fallback.

### 2.3 Create an SSH key pair

- [ ] **2.3.1** AWS Console → **EC2** → **Network & Security** → **Key Pairs** →
      **Create key pair**. Name it `capstone-key`, type **RSA**, format **.pem**.
- [ ] **2.3.2** Save the downloaded `capstone-key.pem` somewhere safe, then:
      ```bash
      mv ~/Downloads/capstone-key.pem ~/.ssh/capstone-key.pem
      chmod 400 ~/.ssh/capstone-key.pem
      ```

### 2.4 Create a security group

- [ ] **2.4.1** EC2 → **Network & Security** → **Security Groups** → **Create
      security group**. Name `capstone-sg`.
- [ ] **2.4.2** Inbound rule: **SSH** (port 22), source **My IP** (AWS auto-fills your
      current IP). No other inbound rules needed.

---

## Section 3 — Launch the g4dn Spot instance  *(paid clock starts here)*

### 3.1 Launch configuration

- [ ] **3.1.1** EC2 → **Launch Instance**.
- [ ] **3.1.2** **Name:** `capstone-deepstream`.
- [ ] **3.1.3** **AMI:** search for *"Deep Learning AMI GPU PyTorch"* (Ubuntu 22.04).
      This image already has the NVIDIA driver, Docker, and the NVIDIA Container
      Toolkit installed — that saves significant GPU-billed setup time.
- [ ] **3.1.4** **Instance type:** `g4dn.xlarge`.
- [ ] **3.1.5** **Key pair:** select `capstone-key`.
- [ ] **3.1.6** **Network settings:** select existing security group `capstone-sg`.
- [ ] **3.1.7** **Storage:** at least **80 GiB gp3** (DeepStream + Triton images +
      MOT16 archive + model = ~30–40 GiB; 80 leaves headroom).
- [ ] **3.1.8** **Advanced details → Purchasing option:** check **Request Spot
      instances**. Leave the price as the default (current Spot price). Persistent
      request: **off**. Interruption behavior: **Terminate**.
- [ ] **3.1.9** Click **Launch instance**. Wait until state is **Running** and the
      status checks are green (~1–2 min).
- [ ] **3.1.10** Note the instance's **Public IPv4 DNS** (e.g.
      `ec2-3-95-xxx-xxx.compute-1.amazonaws.com`).

### 3.2 SSH in

From your Mac:

```bash
ssh -i ~/.ssh/capstone-key.pem ubuntu@<PUBLIC_DNS_FROM_3.1.10>
```

Expect a prompt about the host fingerprint — type `yes`.

### 3.3 Copy the project onto the instance

From a **second terminal on your Mac** (still SSHed terminal stays open):

```bash
cd "/Users/yfrimpong/AI/Certified Infra AI Expert End-to-End GPU-Accelerated AI/Capstone Project"
rsync -avz --exclude 'output/' --exclude 'data/raw/' --exclude 'data/input.mp4' \
  -e "ssh -i ~/.ssh/capstone-key.pem" \
  "1 - capstone/" \
  ubuntu@<PUBLIC_DNS>:/home/ubuntu/capstone/
```

Back in the SSH terminal, confirm:

```bash
ls /home/ubuntu/capstone
cd /home/ubuntu/capstone
```

### 3.4 One-time setup on the instance

```bash
# Confirm GPU is visible (Deep Learning AMI ships drivers + toolkit already)
nvidia-smi -L
docker run --rm --gpus all nvcr.io/nvidia/cuda:12.3.2-base-ubuntu22.04 nvidia-smi -L

# If either fails, run our bootstrap script (handles plain-Ubuntu AMI gaps):
bash scripts/setup_ec2.sh

# Install the NGC CLI (one-liner)
wget --content-disposition https://api.ngc.nvidia.com/v2/resources/nvidia/ngc-apps/ngc_cli/versions/3.41.4/files/ngccli_linux.zip -O ngccli.zip
unzip -q ngccli.zip && chmod +x ngc-cli/ngc && sudo mv ngc-cli /opt/ngc-cli
echo 'export PATH=/opt/ngc-cli:$PATH' >> ~/.bashrc && export PATH=/opt/ngc-cli:$PATH

# Authenticate to NGC (paste your key from §1.3 when prompted)
ngc config set

# Also log Docker into nvcr.io so the base images can be pulled
docker login nvcr.io
#   Username: $oauthtoken
#   Password: <paste the same NGC key>
```

---

## Section 4 — Run the pipeline  *(still paid; one focused session)*

All from `/home/ubuntu/capstone` on the instance:

```bash
# Step 3: Download PeopleNet                              (~1 min, model is small)
bash models/download_peoplenet.sh

# Step 4: Build the TensorRT engine                       (~3–5 min, GPU work)
bash scripts/convert_tensorrt.sh

# Step 2: Get the input video                             (~5–15 min, MOT16 is ~1.9 GB)
bash data/download_dataset.sh
bash data/build_video.sh

# Step 5+6: Build the image and run the pipeline          (~10 min first time)
bash scripts/run_local.sh
#   -> output/result.mp4 + output/run_local.log

# Step 7 (optional): Triton variant
bash scripts/run_triton.sh
#   -> output/result_triton.mp4 + output/run_triton.log
```

### 4.1 Verify the demo

- [ ] `output/result.mp4` plays and shows: bounding boxes on people, a green ROI
      polygon outline, an in-zone count overlaid on each frame.
- [ ] `grep -i fps output/run_local.log` shows ≥25 FPS.
- [ ] At frames where ≥4 people are in the polygon, an overcrowding event appears in
      the log.

### 4.2 Pull the demo video back to your Mac

From your Mac:

```bash
mkdir -p "/Users/yfrimpong/AI/Certified Infra AI Expert End-to-End GPU-Accelerated AI/Capstone Project/1 - capstone/output"
rsync -avz -e "ssh -i ~/.ssh/capstone-key.pem" \
  ubuntu@<PUBLIC_DNS>:/home/ubuntu/capstone/output/ \
  "/Users/yfrimpong/AI/Certified Infra AI Expert End-to-End GPU-Accelerated AI/Capstone Project/1 - capstone/output/"
```

---

## Section 5 — Teardown  *(stop the cost clock — do not skip!)*

- [ ] **5.1** In AWS console: EC2 → **Instances** → select `capstone-deepstream` →
      **Instance state** → **Terminate instance**. Confirm.
- [ ] **5.2** Verify the instance state shows **Terminated** (it disappears from the
      default view after ~15 min — that's expected).
- [ ] **5.3** **Sanity check the bill:** AWS Console → **Billing and Cost
      Management** → **Bills** → current month. Should show only a few dollars in
      EC2 charges.

> The Spot instance, the EBS volume attached to it, and the Public IPv4 are all
> billed by the second/hour. Terminate removes the instance and the EBS volume
> together. Releasing the public IP is automatic on terminate.

---

## Section 6 — After Phase B (Mac, free)

- [ ] **6.1** Fill in the **Results table** in `docs/project_report.md` from your
      `output/run_local.log` (FPS) and visual inspection.
- [ ] **6.2** (Optional) Screen-record `output/result.mp4` playback as the demo video,
      or just submit `output/result.mp4` itself.
- [ ] **6.3** Package the three deliverables for submission:
      - `docs/project_report.md` (export to PDF/DOCX if required)
      - `configs/`, `docker/`, `scripts/`, `models/`, `README.md` zipped
      - `output/result.mp4`

Done.

---

## Expected total cost

| Item | Approx |
|------|--------|
| g4dn.xlarge Spot, ~1 hour (covers setup + conversion + run + buffer) | ~$0.15–0.25 |
| 80 GiB gp3 EBS, ~1 hour | ~$0.01 |
| Data transfer out (pulling result.mp4, ~200 MB) | ~$0.02 |
| **Total** | **well under $1** |

If you do everything in one focused session you can finish in ~30–45 GPU-billed
minutes after the AMI boots.
