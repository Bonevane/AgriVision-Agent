# from PIL import Image
from dataset import get_loader
import torch
from torchvision import transforms
from util import save_tensor_img, Logger
from tqdm import tqdm
from torch import nn
import os
from models.main import *
import argparse
import gc
# import numpy as np
# import cv2
# from skimage import img_as_ubyte


def main(args):
    # Init model
    device = torch.device("cuda")
    
    # Clear GPU cache before starting
    torch.cuda.empty_cache()
    
    model = DCFM()
    model = model.to(device)
    try:
        # modelname = os.path.join(args.param_root, 'best_ep198_Smeasure0.7019.pth')
        modelname = "/home/tukl/Desktop/Saim/Co-salient-feature-extraction-for-WRD/DCFM-master/best_ep12_Smeasure0.7256.pth"
        dcfmnet_dict = torch.load(modelname)
        print('loaded', modelname)
    except:
        dcfmnet_dict = torch.load(os.path.join(args.param_root, 'dcfm.pth'))

    model.to(device)
    model.dcfmnet.load_state_dict(dcfmnet_dict)
    model.eval()
    model.set_mode('test')
    
    # Print GPU memory usage
    print(f"GPU memory allocated: {torch.cuda.memory_allocated()/1024**3:.2f} GB")
    print(f"GPU memory reserved: {torch.cuda.memory_reserved()/1024**3:.2f} GB")

    tensor2pil = transforms.ToPILImage()
    for testset in ['NWRD']:
        if testset == 'CoCA':
            test_img_path = './data/images/CoCA/'
            test_gt_path = './data/gts/CoCA/'
            saved_root = os.path.join(args.save_root, 'CoCA')
        elif testset == 'CoSOD3k':
            test_img_path = './data/images/CoSOD3k/'
            test_gt_path = './data/gts/CoSOD3k/'
            saved_root = os.path.join(args.save_root, 'CoSOD3k')
        elif testset == 'CoSal2015':
            test_img_path = './data/images/CoSal2015/'
            test_gt_path = './data/gts/CoSal2015/'
            saved_root = os.path.join(args.save_root, 'CoSal2015')
        elif testset == 'NWRD':
            test_img_path = '/home/tukl//Desktop/Saim/CADC (saim)/rust_cosaliency_nwrdf/images'
            test_gt_path = '/home/tukl/Desktop/Saim/CADC (saim)/rust_cosaliency_nwrdf/masks'
            saved_root = os.path.join(args.save_root, 'NWRD')
        else:
            print('Unkonwn test dataset')
            print(args.dataset)
        
        test_loader = get_loader(
            test_img_path, test_gt_path, args.size, 1, istrain=False, shuffle=False, num_workers=0, pin=False)

        print(f"Processing {len(test_loader)} batches for {testset}")
        
        for batch_idx, batch in enumerate(tqdm(test_loader)):
            # Clear cache before processing each batch
            if batch_idx % 1 == 0:  # Clear every batch for memory efficiency
                torch.cuda.empty_cache()
                gc.collect()
            
            try:
                with torch.no_grad():  # Disable gradient computation for inference
                    inputs = batch[0].to(device).squeeze(0)
                    gts = batch[1].to(device).squeeze(0)
                    subpaths = batch[2]
                    ori_sizes = batch[3]
                    
                    # Process in smaller chunks if batch is too large
                    if inputs.shape[0] > args.max_batch_size:
                        print(f"Warning: Batch size {inputs.shape[0]} exceeds max_batch_size {args.max_batch_size}")
                        print("Processing in smaller chunks...")
                        
                        # Process in chunks
                        chunk_size = args.max_batch_size
                        all_preds = []
                        
                        for i in range(0, inputs.shape[0], chunk_size):
                            end_idx = min(i + chunk_size, inputs.shape[0])
                            inputs_chunk = inputs[i:end_idx]
                            gts_chunk = gts[i:end_idx]
                            
                            scaled_preds_chunk = model(inputs_chunk, gts_chunk)
                            scaled_preds_chunk = torch.sigmoid(scaled_preds_chunk[-1])
                            all_preds.append(scaled_preds_chunk.cpu())  # Move to CPU to save GPU memory
                            
                            # Clear chunk from GPU
                            del inputs_chunk, gts_chunk, scaled_preds_chunk
                            torch.cuda.empty_cache()
                        
                        scaled_preds = torch.cat(all_preds, dim=0).to(device)
                        del all_preds
                    else:
                        scaled_preds = model(inputs, gts)
                        scaled_preds = torch.sigmoid(scaled_preds[-1])
                    
                    # Create output directory
                    os.makedirs(os.path.join(saved_root, subpaths[0][0].split('/')[0]), exist_ok=True)
                    num = gts.shape[0]
                    
                    for inum in range(num):
                        subpath = subpaths[inum][0]
                        ori_size = (ori_sizes[inum][0].item(), ori_sizes[inum][1].item())
                        res = nn.functional.interpolate(scaled_preds[inum].unsqueeze(0), 
                                                      size=ori_size, mode='bilinear', align_corners=True)
                        save_tensor_img(res, os.path.join(saved_root, subpath))
                    
                    # Clear variables to free memory
                    del inputs, gts, scaled_preds, res
                    
            except torch.cuda.OutOfMemoryError as e:
                print(f"CUDA OOM error on batch {batch_idx}: {e}")
                print("Clearing cache and skipping this batch...")
                torch.cuda.empty_cache()
                gc.collect()
                continue
            except Exception as e:
                print(f"Error processing batch {batch_idx}: {e}")
                continue


if __name__ == '__main__':
    # Parameter from command line
    parser = argparse.ArgumentParser(description='DCFM Testing Script with Memory Optimization')
    parser.add_argument('--size',
                        default=224,
                        type=int,
                        help='input size (reduce this if you have memory issues)')
    parser.add_argument('--param_root', default='/data1/dcfm/temp', type=str, help='model folder')
    parser.add_argument('--save_root', default='./CoSODmaps/pred', type=str, help='Output folder')
    parser.add_argument('--max_batch_size', default=4, type=int, 
                        help='Maximum batch size to process at once (reduce for memory issues)')

    args = parser.parse_args()
    
    print(f"Configuration:")
    print(f"  Input size: {args.size}x{args.size}")
    print(f"  Max batch size: {args.max_batch_size}")
    print(f"  Save root: {args.save_root}")

    main(args)



