import pandas as pd
from pathlib import Path

# Load the workbook (Assuming you use openpyxl for Excel parsing)
workbook = ox.load_workbook('nutritious-meal-plan.xlsx', read_only=False, keep_vba=True)
sheet_names = workbook.sheetnames
for sheet_name in sheet_names:
    # Read each sheet with pandas DataFrame to manipulate and store it locally.
    df = pd.read_excel(workbook[sheet_name], engine='openpyxl')
    # Store the dataframe as CSV. Assuming a directory named `data` within your project folder is used for this purpose, otherwise you provide an alternative path
    df.to_csv(Path('data/{sheet_name}.csv'), index=False)
